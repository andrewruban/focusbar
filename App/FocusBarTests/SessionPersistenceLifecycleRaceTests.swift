import Testing
import Foundation
import FocusCore
@testable import FocusBar

/// A store whose reads and writes take real time, so a test can act in the window a caller leaves
/// open — and can prove a caller truly awaited an outstanding write.
actor DelayedSessionStoring: SessionStoring {
    var stubbedSnapshot: Snapshot?
    /// Makes `loadLiveSnapshot()` throw instead of returning `stubbedSnapshot` — drives
    /// `restore()` into its unreadable-snapshot catch branch, the same way a corrupt row would.
    var loadError: Error?
    let loadDelay: Duration
    let writeDelay: Duration
    /// Applied to recordCompletedFocus only, so a slow record write can be left in flight while
    /// the exit flush's own snapshot write is instant — otherwise the flush's own latency masks
    /// whether it actually awaited anything.
    let recordDelay: Duration
    private(set) var recordedSessions: [FocusSession] = []
    private(set) var savedSnapshots: [Snapshot] = []
    private(set) var noticesOnWrites: [PendingNotice] = []
    private(set) var completedWrites = 0

    /// How many of the first snapshot writes are slow. Lets a test make *one specific* write
    /// (the launch restore's) linger while every later write — notably the exit flush's own — is
    /// instant. Without that asymmetry a slow flush write outlives the write it is supposed to be
    /// waiting for, and the test passes whether or not the flush actually waits.
    let slowWrites: Int
    private var snapshotWriteCount = 0

    /// Which instant `loadLiveSnapshot()` samples its row at — call time (`false`, the default) or
    /// completion of the read (`true`). Both are physically realistic for a real SQLite read whose
    /// latency `loadDelay` models: a real read can return either the row present when it started
    /// or a row written while it was in flight, depending on isolation level and timing. **Selection
    /// rule:** opt in (`true`) only when the case's premise is that the read must observe a write
    /// issued strictly AFTER the read began — e.g. proving a drain landed before the read resumed.
    /// Leave at the default (`false`) whenever the case's premise is a stale row the read must NOT
    /// see move — the far more common shape, and the one silently broken when an earlier round
    /// defaulted this to "on" (round 7, F74): the F16 and F54 regression tests both start (F54:
    /// then cancel) a focus WHILE a read is in flight; the chained write landed in `savedSnapshots`
    /// before the read resumed (the store actor is free during the read's `Task.sleep`), and
    /// sampling-at-completion then returned the LIVE snapshot instead of the seeded stub — so even
    /// with `restore()`'s guard deleted outright, both tests kept passing, because the "stale"
    /// snapshot being reconciled was no longer stale. Verified directly: with the guard removed,
    /// both cases passed before this flag existed and failed once it defaulted back to `false`.
    /// Renamed from `readsOwnWrites` (round 8, F86) — that name described every real store's
    /// eventual consistency, not the specific choice this flag makes, so a new case had no
    /// principle to pick by beyond "which two tests it broke".
    let samplesRowAtCompletion: Bool

    init(
        loadDelay: Duration = .zero,
        writeDelay: Duration = .zero,
        recordDelay: Duration = .zero,
        slowWrites: Int = .max,
        samplesRowAtCompletion: Bool = false
    ) {
        self.loadDelay = loadDelay
        self.writeDelay = writeDelay
        self.recordDelay = recordDelay
        self.slowWrites = slowWrites
        self.samplesRowAtCompletion = samplesRowAtCompletion
    }

    func setStubbedSnapshot(_ snapshot: Snapshot?) { stubbedSnapshot = snapshot }
    func setLoadError(_ error: Error?) { loadError = error }
    struct Failure: Error {}

    /// Signalling that the read has STARTED, so a test can act inside the window rather than
    /// guessing at it with a wall-clock sleep short enough to land there (review 2026-08-05
    /// round 2, F31). Without this, a stalled host let `restore()` finish first and the race test
    /// passed without ever entering the race.
    private var loadHasBegun = false
    private var loadBegunWaiters: [CheckedContinuation<Void, Never>] = []

    func waitUntilLoadBegins() async {
        if loadHasBegun { return }
        await withCheckedContinuation { loadBegunWaiters.append($0) }
    }

    private func signalLoadBegan() {
        loadHasBegun = true
        for waiter in loadBegunWaiters { waiter.resume() }
        loadBegunWaiters.removeAll()
    }

    /// The same handshake for writes, so a test can act once a write is genuinely in flight
    /// rather than guessing when it started.
    private var writeHasBegun = false
    private var writeBegunWaiters: [CheckedContinuation<Void, Never>] = []

    func waitUntilWriteBegins() async {
        if writeHasBegun { return }
        await withCheckedContinuation { writeBegunWaiters.append($0) }
    }

    private func signalWriteBegan() {
        writeHasBegun = true
        for waiter in writeBegunWaiters { waiter.resume() }
        writeBegunWaiters.removeAll()
    }

    func loadLiveSnapshot() async throws -> Snapshot? {
        signalLoadBegan()
        if loadDelay != .zero { try? await Task.sleep(for: loadDelay) }
        if let loadError { throw loadError }
        // Sample at completion ONLY when opted in (round 6, F65; gated round 7, F74 — see
        // `samplesRowAtCompletion`'s doc for the selection rule and why defaulting it "on" silently
        // broke two regression tests). Without opting in, a test asserting "the read still sees the
        // seeded stub, unaffected by any write" keeps that guarantee.
        guard samplesRowAtCompletion else { return stubbedSnapshot }
        return savedSnapshots.last ?? stubbedSnapshot
    }
    /// Shared by `saveLiveSnapshot` and `recordCompletedFocus` — `slowWrites` counts SNAPSHOT
    /// writes regardless of which method issued them, so "only the first N linger" holds for both
    /// (round 6, F69: `recordCompletedFocus` used to ignore `slowWrites` entirely, silently making
    /// every record write slow the moment a test combined the two — the same asymmetry F61 was
    /// raised to close, half-fixed).
    private func applySnapshotWriteDelay(_ delay: Duration) async {
        snapshotWriteCount += 1
        let isSlow = snapshotWriteCount <= slowWrites
        if delay != .zero, isSlow { try? await Task.sleep(for: delay) }
    }

    func saveLiveSnapshot(_ snapshot: Snapshot, markingPending notice: PendingNotice?) async throws {
        signalWriteBegan()
        await applySnapshotWriteDelay(writeDelay)
        savedSnapshots.append(snapshot)
        if let notice { noticesOnWrites.append(notice) }
        completedWrites += 1
    }
    func recordCompletedFocus(
        _ session: FocusSession,
        advancingTo snapshot: Snapshot,
        markingPending notice: PendingNotice?
    ) async throws {
        // Symmetric with saveLiveSnapshot (round 5, F61): the two used to diverge — this path
        // never signalled write-begin, so waitUntilWriteBegins() would suspend forever if the
        // FIRST write under test were a record write, burning the suite's 1-minute time limit and
        // reporting a timeout instead of the real failure; and it discarded advancingTo:/
        // markingPending:, so an assertion about a notice riding a completed-focus write failed
        // for the wrong reason.
        signalWriteBegan()
        await applySnapshotWriteDelay(recordDelay != .zero ? recordDelay : writeDelay)
        recordedSessions.append(session)
        savedSnapshots.append(snapshot)
        if let notice { noticesOnWrites.append(notice) }
        completedWrites += 1
    }
    func loadHistory() async throws -> HistoryLoadResult { HistoryLoadResult(sessions: [], hadDamagedRecords: false) }
    func setNoticePending(_ notice: PendingNotice, _ isPending: Bool) async throws {}
    func pendingNotices() async throws -> Set<PendingNotice> { [] }
}

/// `.timeLimit` because two cases here block on a continuation the store double resumes. The
/// handshake is correct today — `restore()` always reads, so `loadLiveSnapshot` always fires it —
/// but if a future early-out skipped the read, the awaiting test would suspend forever and Swift
/// Testing applies no default limit, so the gate would hang instead of reporting a failure
/// (review 2026-08-05 round 3, F44). A minute is far beyond the ~200 ms these need.
@MainActor
@Suite("Launch and exit lifecycle races (F16, F17)", .timeLimit(.minutes(1)))
struct SessionPersistenceLifecycleRaceTests {

    /// F16 — the status item and popover are live while restore() awaits the disk read. A focus
    /// started in that window was silently clobbered by reconcile, and its own transition write was
    /// suppressed by isApplyingControlledReconcile, so it vanished from memory AND disk.
    @Test("a focus started while restore is still reading is not clobbered")
    func startDuringRestoreSurvives() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        let store = DelayedSessionStoring(loadDelay: .milliseconds(120))
        await store.setStubbedSnapshot(makeSnapshot(state: .idle, capturedAt: clock.now))

        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)

        let restoring = Task { @MainActor in await coordinator.restore() }

        // Wait for the store to report the read has STARTED, rather than sleeping and hoping the
        // window is still open. The previous version raced a 30 ms sleep against a 120 ms load: on
        // a stalled host restore() finished first and the assertion below passed vacuously,
        // without the guard under test ever being reached (review 2026-08-05 round 2, F31).
        await store.waitUntilLoadBegins()

        // The Engineer clicks through and starts a focus before the read lands.
        controller.start(focusDuration: .seconds(1500), title: "started during launch")
        await restoring.value
        try await Task.sleep(for: .milliseconds(40))

        guard case .focus(let remaining) = controller.state else {
            Issue.record("a focus started during restore was clobbered; state = \(controller.state)")
            return
        }
        // The stored snapshot was idle, so a reconcile would have reset the session outright.
        // Asserting the live focus is intact — not merely that SOME focus exists — is what
        // distinguishes "the guard held" from "the timing happened to work out".
        #expect(remaining == .seconds(1500),
                "the live focus must be untouched by the snapshot that arrived mid-launch")
        #expect(controller.snapshot().title == "started during launch",
                "the Engineer's own input wins over the stored idle snapshot")
        withExtendedLifetime(controller) {}
    }

    /// F39 — `pendingWrite` was documented as the chain "every owed write links onto … so the exit
    /// flush has one handle to await", but only *transition* writes ever linked onto it. The
    /// restore and wake writes ran off-chain, so ⌘Q during a launch restore returned without
    /// awaiting the write carrying the AC-01/AC-05 notice — the very anomaly ADR-0005 made the
    /// notice atomic to prevent, reappearing at exit (review 2026-08-05 round 3).
    @Test("the exit flush waits for an in-flight RESTORE write, not only transition writes")
    func exitFlushAwaitsInFlightRestoreWrite() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        // Only the restore's own write lingers; the flush's write is instant, so the flush cannot
        // pass this test simply by being slow itself.
        let store = DelayedSessionStoring(writeDelay: .milliseconds(200), slowWrites: 1)
        // A retained focus: restore will reconcile it and write, carrying the restore banner.
        await store.setStubbedSnapshot(
            makeSnapshot(state: .focus(remaining: .seconds(1500)), capturedAt: clock.now)
        )
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)

        let restoring = Task { @MainActor in await coordinator.restore() }
        // Act only once the restore write is genuinely in flight — no sleep-and-hope.
        await store.waitUntilWriteBegins()

        // The Engineer hits ⌘Q. Termination is gated on this call alone.
        await coordinator.flushBeforeExit()

        #expect(await store.completedWrites >= 2, """
            the flush returned while the restore write was still in flight — the process would be \
            allowed to exit with the restored snapshot and its banner unsaved
            """)
        #expect(await store.noticesOnWrites.contains(.restoreBanner),
                "the notice-carrying restore write must have landed before exit")
        await restoring.value
        withExtendedLifetime(controller) {}
    }

    /// F45 — `flushBeforeExit()` awaits `pendingWrite`, but `pendingWrite` is `nil` for the whole of
    /// `restore()`'s disk read: it is only assigned once `chainedThrowing` runs, which happens
    /// AFTER the read completes and `reconcile` has been applied. So a ⌘Q that lands while the read
    /// is still in flight sees no pending write to drain, and `flushBeforeExit` — finding the
    /// engine at its construction-time `.idle` — writes idle straight over the retained session on
    /// disk. The Engineer's next launch opens empty: the silent total loss spec N1 forbids
    /// (review 2026-08-05 round 4, F45).
    @Test("flushBeforeExit landing during the restore READ does not overwrite the retained session")
    func flushDuringRestoreReadPreservesTheRetainedSession() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        let store = DelayedSessionStoring(loadDelay: .milliseconds(150))
        await store.setStubbedSnapshot(
            makeSnapshot(state: .focus(remaining: .seconds(1500)), capturedAt: clock.now)
        )
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)

        let restoring = Task { @MainActor in await coordinator.restore() }
        // Act once the read is genuinely in flight — the exact window where pendingWrite is nil
        // and the engine is still idle-by-construction.
        await store.waitUntilLoadBegins()

        // The Engineer hits ⌘Q while the disk read is still outstanding.
        await coordinator.flushBeforeExit()
        await restoring.value

        let idleWrites = await store.savedSnapshots.filter {
            if case .idle = $0.state { return true }
            return false
        }
        #expect(idleWrites.isEmpty,
                "a flush that lands mid-restore must never persist idle over a session on disk")

        if case .focus = controller.state {} else {
            Issue.record("the retained focus must survive a flush that lands mid-restore, got \(controller.state)")
        }
        withExtendedLifetime(controller) {}
    }

    /// F54 — the F16 guard's proxy for "no live input yet" is `if case .idle = controller.state`.
    /// A start-THEN-cancel inside the read window (spec §6 budgets it at up to 500 ms) leaves the
    /// engine back at `.idle`, so the guard does not fire: `restore()` goes on to reconcile the
    /// snapshot it read BEFORE the cancel and applies it — reversing the Engineer's own
    /// cancellation and resurrecting exactly the ghost AC-07 forbids ("a cancelled or idle state
    /// is itself persisted so a stale earlier session cannot come back"). Missed by all five
    /// rounds; same window and class as F16/F45 (review 2026-08-05 round 5, F54).
    @Test("a start-then-cancel during the restore READ does not resurrect the stale snapshot (AC-07)")
    func startThenCancelDuringRestoreReadStaysIdle() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        let store = DelayedSessionStoring(loadDelay: .milliseconds(150))
        // A retained non-idle session on disk — resurrecting it is exactly the ghost under test.
        await store.setStubbedSnapshot(
            makeSnapshot(state: .focus(remaining: .seconds(1500)), capturedAt: clock.now)
        )
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)

        let restoring = Task { @MainActor in await coordinator.restore() }
        await store.waitUntilLoadBegins()

        // The Engineer starts AND cancels before the read lands — a deliberate act, not "nothing
        // has happened yet", even though the engine is back at .idle by the time restore checks.
        controller.start(focusDuration: .seconds(1500), title: "started during launch")
        controller.cancel()

        await restoring.value

        if case .idle = controller.state {} else {
            Issue.record("the cancelled session must not be resurrected by the pending restore, got \(controller.state)")
        }
        withExtendedLifetime(controller) {}
    }

    /// F64 — the comment justifying `hasSeenLiveInput` as a replacement for the plain state check
    /// claimed "every transition sets it before changing state", but `attach`'s closure returns
    /// early whenever `isApplyingControlledReconcile` is true — so a wake's own reconcile call
    /// moves the engine away from `.idle` WITHOUT setting the flag. A late-arriving `restore()`
    /// (its own read landing after the wake) then sees `hasSeenLiveInput == false` and proceeds to
    /// reconcile the stale, pre-wake snapshot it read — clobbering the wake-realigned session
    /// (review 2026-08-06 round 6, F64). Reproduced deterministically (wake fully settles, THEN
    /// restore runs) rather than via real concurrency, since the logical defect — a
    /// controlled-reconcile state change not registering as "live input already won" — is the same
    /// either way.
    @Test("restore() must not reconcile a stale snapshot over a session wake already realigned")
    func restoreAfterWakeDoesNotReapplyStaleSnapshot() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        // samplesRowAtCompletion: true — the wake's own write below must be what the later
        // restore() reads, not the original seeded stub (F74).
        let store = DelayedSessionStoring(samplesRowAtCompletion: true)
        // The pre-wake row on disk, read once by realignAfterWake() below.
        await store.setStubbedSnapshot(
            makeSnapshot(state: .focus(remaining: .seconds(1500)), capturedAt: clock.now)
        )
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)

        // Wake realigns first — moves the engine via a CONTROLLED reconcile, which must not count
        // as "nothing has happened yet".
        await coordinator.realignAfterWake()
        guard case .focus(let afterWake) = controller.state else {
            Issue.record("setup failed: wake should have realigned to .focus, got \(controller.state)")
            return
        }
        #expect(afterWake == .seconds(1500))

        // Time passes; restore() runs and reads the row the WAKE itself just wrote (read-your-
        // writes), still stamped at the pre-advance time. It must treat the engine's already-
        // non-idle state (however it got there) as live input having already won.
        clock.advance(by: .seconds(300))
        await coordinator.restore()

        guard case .focus(let afterRestore) = controller.state else {
            Issue.record("restore() must not clobber the wake-realigned session, got \(controller.state)")
            return
        }
        #expect(afterRestore == .seconds(1500),
                "restore() re-applied the stale pre-wake snapshot instead of leaving the wake-realigned state alone")
        withExtendedLifetime(controller) {}
    }

    /// F65 — `realignAfterWake` never drains `pendingWrite` before reading, unlike
    /// `flushBeforeExit`, which does for exactly this reason. A wake landing while a transition
    /// write is still outstanding can read a stored row that lags the engine and reconcile it,
    /// silently reverting the Engineer's own action — the F06 failure mode on the in-flight branch
    /// rather than the failing branch (review 2026-08-06 round 6, F65).
    @Test("a wake must drain any in-flight write before reading, so it can't reconcile a stale row over it")
    func wakeDrainsPendingWriteBeforeReading() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        // samplesRowAtCompletion: true — the whole point of this test is that DRAINING lets the
        // start's write land BEFORE the wake's read, so the read sees the live focus rather than
        // the stale idle stub; without the drain the read would return the stub instead (F74).
        let store = DelayedSessionStoring(writeDelay: .milliseconds(200), slowWrites: 1, samplesRowAtCompletion: true)
        await store.setStubbedSnapshot(makeSnapshot(state: .idle, capturedAt: clock.now))

        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)

        controller.start(focusDuration: .seconds(1500), title: "started just before a wake")
        // The transition write for `start` is chained and slow. Act once it is genuinely in flight.
        await store.waitUntilWriteBegins()

        // A wake fires while that write is still outstanding.
        await coordinator.realignAfterWake()

        guard case .focus(let remaining) = controller.state else {
            Issue.record("a wake mid-write must not roll the just-started focus back to a stale stored row, got \(controller.state)")
            return
        }
        #expect(remaining == .seconds(1500),
                "the wake must not have reconciled a stale row while the start's own write was still in flight")
        withExtendedLifetime(controller) {}
    }

    /// F46 — F39 chained the restore SUCCESS path and the wake write, but the AC-05
    /// unrestorable-reset write (the catch branch that replaces an unreadable snapshot with idle,
    /// carrying `.unrestorableState` in the same write) was still off-chain. ⌘Q while that write
    /// was in flight returned without awaiting it — the "couldn't be restored and was reset"
    /// notice, ADR-0005 made atomic, lost at exit exactly like F39 described for the happy path
    /// (review 2026-08-05 round 4, F46).
    @Test("the exit flush waits for an in-flight UNRESTORABLE-RESET write, not only the happy restore path")
    func exitFlushAwaitsInFlightUnrestorableResetWrite() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        // Only the reset write lingers; the flush's own write (if any) is instant.
        let store = DelayedSessionStoring(writeDelay: .milliseconds(200), slowWrites: 1)
        await store.setLoadError(DelayedSessionStoring.Failure())

        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)

        let restoring = Task { @MainActor in await coordinator.restore() }
        // Act only once the reset write is genuinely in flight.
        await store.waitUntilWriteBegins()

        // The Engineer hits ⌘Q. Termination is gated on this call alone.
        await coordinator.flushBeforeExit()

        #expect(await store.completedWrites >= 1, """
            the flush returned while the AC-05 unrestorable-reset write was still in flight — the \
            process would be allowed to exit with the "couldn't be restored" notice unsaved
            """)
        #expect(await store.noticesOnWrites.contains(.unrestorableState),
                "the notice-carrying reset write must have landed before exit")
        await restoring.value
        withExtendedLifetime(controller) {}
    }

    /// F72 — `await pendingWrite?.value` reads the chain tail ONCE. That await releases the main
    /// actor, and a completion firing in exactly that window chains a NEW write onto `pendingWrite`
    /// that the already-captured tail never sees. At exit, `flushBeforeExit` then advances the
    /// snapshot past a completed focus whose record write may never land — the record is gone and
    /// no retained snapshot describes it as finishing, which is exactly the ordering AC-06b says
    /// can only ever cost a duplicate, never a record (review 2026-08-06 round 7, F72). `slowWrites:
    /// 2` makes BOTH the start's snapshot write (150 ms) and the completion's record write (an
    /// additional 50 ms, chained behind it) slow — deterministically wide apart from flush's own
    /// instant third write, so this does not depend on scheduler tie-breaking.
    @Test("the exit flush drains a write chained DURING its own drain, not only the one it started with")
    func flushDrainsAWriteChainedDuringItsOwnDrain() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        let store = DelayedSessionStoring(
            writeDelay: .milliseconds(150), recordDelay: .milliseconds(50), slowWrites: 2
        )
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)

        controller.start(focusDuration: .seconds(1500), title: nil)
        // Write #1 (the start transition) is now chained and slow.
        await store.waitUntilWriteBegins()

        // Deterministic handshake, not a guessed sleep (round 8, F81 — the 60 ms version of this
        // test measured false-passing roughly 1 run in 9 across independent verification runs).
        // `onDrainBegan` fires synchronously the instant flushBeforeExit's drain begins; by
        // construction (no suspension point between the hook and the drain's first `await`) flush
        // has, by the time this test resumes, already captured write #1 as its tail and is
        // suspended awaiting it — precisely the window this test needs to act inside.
        var flushing: Task<Void, Never>!
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            coordinator.onDrainBegan = { continuation.resume() }
            flushing = Task { @MainActor in await coordinator.flushBeforeExit() }
        }
        coordinator.onDrainBegan = nil

        // Complete the focus NOW — chaining write #2 (the completion record) behind write #1,
        // which flush has already committed to awaiting without having seen this one.
        clock.advance(by: .seconds(1600))
        controller.tick()
        controller.finishOvertime()

        await flushing.value

        // Asserted the instant the flush returns — the point at which a real quit would already
        // have let the process exit. Sleeping afterward would let write #2 land on its own and
        // mask exactly the bug this test exists to catch.
        #expect(await store.recordedSessions.count == 1,
                "the focus completed during the flush's own drain must still be durable by the time the flush returns")
        withExtendedLifetime(controller) {}
    }

    /// F80 — `flushBeforeExit` read `pendingWake` exactly once (before F72's fix taught it to loop
    /// `pendingWrite`), so a WAKE that started DURING the subsequent write-drain — after flush had
    /// already committed to awaiting a transition write without having seen the wake — was never
    /// awaited. Flush then persisted the un-realigned pre-wake `controller.snapshot()`, and the
    /// wake's own write need not land before the process exits — F73's data loss verbatim, in the
    /// mirror ordering (⌘Q first, wake second) of the one F73's own test covers (review 2026-08-06
    /// round 8, F80).
    @Test("a wake starting AFTER the flush's drain has already begun must still be awaited")
    func flushAwaitsAWakeThatStartsDuringItsOwnDrain() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        // `slowWrites: 2`, not 1: the wake's own completion write must ALSO be slow, or it can
        // land (and get recorded) before flush's un-awaited drain returns purely by luck of
        // scheduling — a race that would pass whether or not flush genuinely awaited the wake.
        // With both writes slow, flush returning before the wake's write is even in flight is only
        // possible if flush skipped awaiting `pendingWake` outright.
        let store = DelayedSessionStoring(writeDelay: .milliseconds(100), slowWrites: 2)
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)

        // A completed restore against a fresh install (nothing retained) — sets
        // hasCompletedRestore, so flushBeforeExit's own guard passes regardless of what happens
        // next, with no side effect on the stub the wake will read later.
        await coordinator.restore()

        // NOW seed the pre-sleep retained snapshot the wake will read.
        await store.setStubbedSnapshot(
            makeSnapshot(state: .focus(remaining: .seconds(1500)), capturedAt: clock.now)
        )

        // A slow transition write, so the flush's drain has something to be awaiting when the
        // wake arrives.
        controller.start(focusDuration: .seconds(1500), title: nil)
        await store.waitUntilWriteBegins()

        // Same handshake as F81's fix above: by the time this resumes, flush has already read
        // `pendingWake` (nil — no wake exists yet) and committed to awaiting the transition write.
        var flushing: Task<Void, Never>!
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            coordinator.onDrainBegan = { continuation.resume() }
            flushing = Task { @MainActor in await coordinator.flushBeforeExit() }
        }
        coordinator.onDrainBegan = nil

        // The wake fires NOW — strictly after flush's one-and-only (pre-fix) read of `pendingWake`.
        clock.advance(by: .seconds(300))
        let waking = Task { @MainActor in await coordinator.realignAfterWake() }

        await flushing.value

        let latestWrite = await store.savedSnapshots.last
        guard case .focus(let remaining) = latestWrite?.state else {
            Issue.record("""
                flushBeforeExit must not persist a pre-wake state while a wake that started \
                DURING its own drain has not yet settled; got \(String(describing: latestWrite))
                """)
            return
        }
        #expect(remaining == .seconds(1200), """
            the retained session must reflect the wake's full realignment, not be reset by a \
            flush that raced ahead of a wake it never awaited
            """)

        await waking.value
        withExtendedLifetime(controller) {}
    }

    /// F73 — `realignAfterWake`'s read has no equivalent of F45's guards: nothing is on the write
    /// chain for the whole of `freshestSnapshotForWake()`, so a ⌘Q landing during a wake's read
    /// writes the UN-realigned engine state stamped `capturedAt = now`. If that lands and the
    /// wake's own write does not (the process is exiting), the retained row claims the pre-sleep
    /// state was current at quit time — the next launch reconciles zero elapsed and the entire
    /// sleep is silently lost, the desync AC-02 forbids (review 2026-08-06 round 7, F73).
    @Test("flushBeforeExit landing during a wake's READ must not discard the realignment")
    func flushDuringWakeReadDoesNotDiscardRealignment() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        // samplesRowAtCompletion: false (the default) — the wake must see the SEEDED pre-sleep stub.
        let store = DelayedSessionStoring(loadDelay: .milliseconds(150))
        // The retained focus from before the sleep — what the wake will read and realign across.
        await store.setStubbedSnapshot(
            makeSnapshot(state: .focus(remaining: .seconds(1500)), capturedAt: clock.now)
        )
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)

        // No prior transition is needed here (round 8, F83 — the previous version's `start()` +
        // `cancel()` + two 20 ms sleeps existed only to make `lastAttemptedSnapshot != nil` before
        // flush ran, but that field is set inside a CHAINED write, so on a loaded host the sleeps
        // could elapse before it landed and flush would bail at its own guard, writing nothing —
        // passing the test whether or not the fix was present). With F80's fix, flushBeforeExit's
        // combined drain awaits `pendingWake` itself before ever reaching its guard, and the
        // wake's own write — once it lands — is what sets `lastAttemptedSnapshot`, satisfying the
        // guard as a genuine consequence of the fix rather than an unrelated setup step.

        // The Mac sleeps 300s, then wakes — the wake's read begins.
        clock.advance(by: .seconds(300))
        let waking = Task { @MainActor in await coordinator.realignAfterWake() }
        await store.waitUntilLoadBegins()

        // The Engineer quits WHILE the wake's read is still in flight.
        await coordinator.flushBeforeExit()

        // Asserted the instant flush returns — the point a real quit would already have let the
        // process exit. `store.savedSnapshots.last` is what the NEXT launch would read back.
        let latestWrite = await store.savedSnapshots.last
        guard case .focus(let remaining) = latestWrite?.state else {
            Issue.record("""
                flushBeforeExit must not persist a pre-wake state while the wake's own read is \
                still in flight; got \(String(describing: latestWrite))
                """)
            return
        }
        #expect(remaining == .seconds(1200), """
            the retained session must reflect the full elapsed sleep (1500 - 300), not be reset \
            by a flush that raced ahead of the wake's own reconcile
            """)

        await waking.value   // drains the wake for cleanup; not part of the assertion above
        withExtendedLifetime(controller) {}
    }

    /// F17 — transition writes are fire-and-forget Tasks; flushBeforeExit only issued its own
    /// snapshot write and never awaited an outstanding recordCompletedFocus, so the durability of a
    /// focus completed seconds before ⌘Q rested on unspecified task ordering.
    @Test("the exit flush waits for an in-flight completed-focus write")
    func exitFlushAwaitsOutstandingRecordWrite() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        // The record write is slow; the flush's own snapshot write is instant. So if the flush
        // does not explicitly await the outstanding record, it returns while that write is still
        // in flight — and the process would be allowed to exit with the focus unsaved.
        let store = DelayedSessionStoring(recordDelay: .milliseconds(150))
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)

        controller.start(focusDuration: .seconds(1500), title: "about to finish")
        try await Task.sleep(for: .milliseconds(10))
        clock.advance(by: .seconds(1600))
        controller.tick()
        controller.finishOvertime()      // emits the completed focus -> a slow record write starts

        // The Engineer hits ⌘Q immediately. Termination is gated on this call alone.
        await coordinator.flushBeforeExit()

        #expect(await store.recordedSessions.count == 1,
                "the completed focus must be durable before the process is allowed to exit")
        withExtendedLifetime(controller) {}
    }

    /// F85 — `performWakeRealignment`'s read window had no live-input guard, unlike `restore()`'s:
    /// a focus started by the Engineer while the wake's read is still in flight was clobbered once
    /// the read landed and reconcile ran over it — the same F16/F54 shape, on the wake path,
    /// narrower than the launch read's and so missed by eight rounds (review round 8, F85).
    @Test("a focus started during the wake's own READ is not clobbered by the pre-sleep snapshot")
    func startDuringWakeReadSurvives() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        let store = DelayedSessionStoring(loadDelay: .milliseconds(120))
        await store.setStubbedSnapshot(makeSnapshot(state: .idle, capturedAt: clock.now))
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)

        clock.advance(by: .seconds(300))
        let waking = Task { @MainActor in await coordinator.realignAfterWake() }
        await store.waitUntilLoadBegins()

        // The Engineer clicks through and starts a focus before the wake's read lands.
        controller.start(focusDuration: .seconds(1500), title: "started during wake's read")
        await waking.value

        guard case .focus(let remaining) = controller.state else {
            Issue.record("a focus started during wake's read was clobbered; state = \(controller.state)")
            return
        }
        // The stubbed snapshot is idle, so a reconcile would have reset the session outright.
        #expect(remaining == .seconds(1500),
                "the live focus must be untouched by the pre-sleep snapshot the wake was reading")
        #expect(controller.snapshot().title == "started during wake's read",
                "the Engineer's own input wins over the stale wake snapshot")
        withExtendedLifetime(controller) {}
    }
}
