import Testing
import Foundation
import FocusCore
@testable import FocusBar

/// A store whose reads and writes take real time, so a test can act in the window a caller leaves
/// open — and can prove a caller truly awaited an outstanding write.
actor DelayedSessionStoring: SessionStoring {

    /// Explicit no-op (review round 4, R4-F3): the protocol no longer provides a default, because
    /// that default silently won dispatch over `SessionStore`'s real implementation and made AC-14's
    /// persisted intent a no-op in production. A double that genuinely does not care about title
    /// writes says so here, in one line, where it is visible.
    func updateSessionTitle(_ title: String, for sessionID: UUID) async throws {}
    var stubbedSnapshot: Snapshot?
    /// Makes `loadLiveSnapshot()` throw instead of returning `stubbedSnapshot` — drives
    /// `restore()` into its unreadable-snapshot catch branch, the same way a corrupt row would.
    var loadError: Error?
    let loadDelay: Duration
    let writeDelay: Duration
    /// Applied to `recordCompletedFocus` UNCONDITIONALLY when non-zero — never gated by
    /// `slowWrites`' shared counter, unlike `writeDelay`. So a slow record write can be left in
    /// flight while the exit flush's own snapshot write is instant — otherwise the flush's own
    /// latency masks whether it actually awaited anything.
    ///
    /// Kept independent of `snapshotWriteCount` on purpose (round 9, F88): when both counted
    /// against the same budget, whichever of two *simultaneously-ready* continuations the runtime
    /// happened to resume first — flush's drain-await, or a chained write's own internal
    /// `await previous.value` — claimed the next budget slot, so an UNRELATED write (flush's own)
    /// could accidentally consume the slot a test meant for the record write, scrambling which one
    /// ended up slow. Measured ~1 run in 20 false-passing `flushDrainsAWriteChainedDuringItsOwnDrain`
    /// as a result. A test that wants a record write on the shared budget instead (the common case,
    /// unaffected by this change) simply leaves `recordDelay` at its default `.zero`.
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

    /// How many of the first `loadLiveSnapshot()` calls are slow (governed by `loadDelay`) — the
    /// read analogue of `slowWrites`. Both a launch `restore()` and a racing `realignAfterWake()`
    /// read through this same actor with the identical `loadDelay`, so without a way to make one
    /// read linger while a later one returns instantly, the two can only race on near-identical
    /// timing instead of resolving in the specific order a case needs (review round 11, F128's
    /// regression test: restore's read must still be in flight when a racing wake's read, reconcile,
    /// and write all land first). Counted against `loadCallCount` below — the same counter the read
    /// handshake uses, since both answer "which read is this."
    let slowReads: Int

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
        slowReads: Int = .max,
        samplesRowAtCompletion: Bool = false
    ) {
        self.loadDelay = loadDelay
        self.writeDelay = writeDelay
        self.recordDelay = recordDelay
        self.slowWrites = slowWrites
        self.slowReads = slowReads
        self.samplesRowAtCompletion = samplesRowAtCompletion
    }

    func setStubbedSnapshot(_ snapshot: Snapshot?) { stubbedSnapshot = snapshot }
    func setLoadError(_ error: Error?) { loadError = error }
    struct Failure: Error {}

    /// Signalling that a read has STARTED, so a test can act inside the window rather than
    /// guessing at it with a wall-clock sleep short enough to land there (review 2026-08-05
    /// round 2, F31). Without this, a stalled host let `restore()` finish first and the race test
    /// passed without ever entering the race.
    ///
    /// Counted, not one-shot (review round 11, F128's collateral tests): once a case needs a
    /// fresh-install `restore()` to run BEFORE the read under test — the precondition
    /// `realignAfterWake` now requires — that restore is itself a read on this same store. A
    /// one-shot latch would resolve on THAT read and let the test proceed before the read it
    /// actually meant to wait for (the wake's) had even begun, racing non-deterministically instead
    /// of synchronizing. `atLeast:` (default 1, the prior one-shot behaviour) lets a case wait for
    /// the Nth read specifically — unlike the write handshake's `atLeast:`, which round 10's F122
    /// found no case ever needed, this one has real, exercised call sites (below).
    ///
    /// **Bounded** (review round 9, R9-F5): both handshakes return `false` once `timeout` passes
    /// with no signal, and every caller `try #require`s the result. They used to await an unbounded
    /// continuation: a regression that stopped the coordinator's live writes (mutation HANG1)
    /// left `SessionPersistenceCancelExitTests.flushBeforeExitAwaitsCompletion` — in a suite with
    /// no `.timeLimit` — suspended until killed at 240 s with no summary, R8-F5's hang one suite
    /// over. The bound lives HERE, on the handshake, rather than only in each suite's
    /// `.timeLimit`, so a new caller in any suite inherits it. The exactness is unchanged: the
    /// signal still resumes the waiter directly, no polling; the timeout only decides a waiter the
    /// signal never reached.
    private var loadCallCount = 0
    private var loadBegunWaiters: [(id: UUID, threshold: Int, continuation: CheckedContinuation<Bool, Never>)] = []

    func waitUntilLoadBegins(atLeast threshold: Int = 1, timeout: Duration = .seconds(5)) async -> Bool {
        if loadCallCount >= threshold { return true }
        let id = UUID()
        return await withCheckedContinuation { continuation in
            loadBegunWaiters.append((id, threshold, continuation))
            Task { try? await Task.sleep(for: timeout); self.expireLoadWaiter(id) }
        }
    }

    private func expireLoadWaiter(_ id: UUID) {
        guard let index = loadBegunWaiters.firstIndex(where: { $0.id == id }) else { return }
        loadBegunWaiters.remove(at: index).continuation.resume(returning: false)
    }

    private func signalLoadBegan() {
        loadCallCount += 1
        let ready = loadBegunWaiters.filter { loadCallCount >= $0.threshold }
        loadBegunWaiters.removeAll { loadCallCount >= $0.threshold }
        for waiter in ready { waiter.continuation.resume(returning: true) }
    }

    /// The same handshake for writes, so a test can act once a write is genuinely in flight rather
    /// than guessing when it started.
    ///
    /// One-shot, like the read handshake above. It briefly took an `atLeast:` threshold on the
    /// premise that a case would need to distinguish the FIRST write beginning from the SECOND
    /// (`flushBeforeExit`'s own final write, as opposed to the write its drain already awaited).
    /// No case ever passed it — every call site, including F100's own regression test that the
    /// justification named, used the default — so at `threshold == 1` the counter was behaviourally
    /// identical to this flag and the doc asserted a need nothing had (round 10, F122). Reinstate a
    /// threshold when a case genuinely needs the second write, not before.
    ///
    /// Bounded exactly like the read handshake above (review round 9, R9-F5 — see there).
    private var writeHasBegun = false
    private var writeBegunWaiters: [(id: UUID, continuation: CheckedContinuation<Bool, Never>)] = []

    func waitUntilWriteBegins(timeout: Duration = .seconds(5)) async -> Bool {
        if writeHasBegun { return true }
        let id = UUID()
        return await withCheckedContinuation { continuation in
            writeBegunWaiters.append((id, continuation))
            Task { try? await Task.sleep(for: timeout); self.expireWriteWaiter(id) }
        }
    }

    private func expireWriteWaiter(_ id: UUID) {
        guard let index = writeBegunWaiters.firstIndex(where: { $0.id == id }) else { return }
        writeBegunWaiters.remove(at: index).continuation.resume(returning: false)
    }

    private func signalWriteBegan() {
        writeHasBegun = true
        for waiter in writeBegunWaiters { waiter.continuation.resume(returning: true) }
        writeBegunWaiters.removeAll()
    }

    func loadLiveSnapshot() async throws -> Snapshot? {
        signalLoadBegan()   // increments loadCallCount
        if loadDelay != .zero, loadCallCount <= slowReads { try? await Task.sleep(for: loadDelay) }
        if let loadError { throw loadError }
        // Sample at completion ONLY when opted in (round 6, F65; gated round 7, F74 — see
        // `samplesRowAtCompletion`'s doc for the selection rule and why defaulting it "on" silently
        // broke two regression tests). Without opting in, a test asserting "the read still sees the
        // seeded stub, unaffected by any write" keeps that guarantee.
        guard samplesRowAtCompletion else { return stubbedSnapshot }
        return savedSnapshots.last ?? stubbedSnapshot
    }
    /// Used by `saveLiveSnapshot`, and by `recordCompletedFocus` whenever `recordDelay` is left at
    /// its default `.zero` — `slowWrites` counts SNAPSHOT writes regardless of which method issued
    /// them, so "only the first N linger" holds for both (round 6, F69: `recordCompletedFocus` used
    /// to ignore `slowWrites` entirely, silently making every record write slow the moment a test
    /// combined the two — the same asymmetry F61 was raised to close, half-fixed). A test that
    /// wants its record write governed by this shared budget instead of `recordDelay`'s
    /// unconditional delay (see that property's doc, round 9, F88) simply leaves `recordDelay` at
    /// `.zero`.
    private func applySnapshotWriteDelay() async {
        snapshotWriteCount += 1
        let isSlow = snapshotWriteCount <= slowWrites
        if writeDelay != .zero, isSlow { try? await Task.sleep(for: writeDelay) }
    }

    func saveLiveSnapshot(_ snapshot: Snapshot, markingPending notice: PendingNotice?) async throws {
        signalWriteBegan()
        await applySnapshotWriteDelay()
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
        if recordDelay != .zero {
            try? await Task.sleep(for: recordDelay)
        } else {
            await applySnapshotWriteDelay()
        }
        recordedSessions.append(session)
        savedSnapshots.append(snapshot)
        if let notice { noticesOnWrites.append(notice) }
        completedWrites += 1
    }
    func loadHistory() async throws -> HistoryLoadResult { HistoryLoadResult(sessions: [], hadDamagedRecords: false) }
    func setNoticePending(_ notice: PendingNotice, _ isPending: Bool) async throws {}
    func pendingNotices() async throws -> Set<PendingNotice> { [] }
}

/// `.timeLimit` because cases here block on continuations the store double resumes. If a future
/// early-out skipped the read or write a case waits on, the wait must end in a failure, not a hang
/// — Swift Testing applies no default limit (review 2026-08-05 round 3, F44). The handshakes
/// themselves are now bounded and `#require`d (review round 9, R9-F5), so a missing signal fails
/// the case within their timeout; this limit stays as the backstop for any other await a
/// regression could strand. A minute is far beyond the ~200 ms these need.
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
        try #require(await store.waitUntilLoadBegins(), "the read under test never began")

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
        try #require(await store.waitUntilWriteBegins(), "the write under test never began")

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
        try #require(await store.waitUntilLoadBegins(), "the read under test never began")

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
        try #require(await store.waitUntilLoadBegins(), "the read under test never began")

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

    /// F64/F103/F112's original scenario — a wake fully realigning the session BEFORE a late-arriving
    /// `restore()` read — is now structurally unreachable: `performWakeRealignment` refuses to do
    /// anything at all before `restore()` has completed (F128), so "wake settles, THEN restore runs"
    /// can no longer happen. That is a strictly stronger fix than the six rounds of bump-site tuning
    /// (F54, F64, F85, F91, F103, F112) that preceded it — it removes the race's precondition instead
    /// of teaching `restore()` to recognise its aftermath. This test pins the two halves of the new
    /// invariant directly: an early wake attempt against a real, reconcilable retained row has NO
    /// effect (no state change, no write — the inertness F128 relies on, and F128's `hasCompletedRestore`
    /// guard specifically, not the pre-existing nil-snapshot guard — round 12, F142), and `restore()`
    /// then reconciles that very same row and delivers AC-01's confirmation entirely on its own, with
    /// no help from — or need to detect — a wake that never ran.
    @Test("a wake attempted before restore has completed is inert; restore() alone reconciles and confirms")
    func wakeBeforeRestoreCompletesIsInertRestoreConfirmsAlone() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        let store = DelayedSessionStoring()
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)

        // Seeded BEFORE the early wake, not after (round 12, F142) — with no snapshot yet stubbed,
        // `freshestSnapshotForWake()` returns `nil` and the pre-existing `guard let snapshot else {
        // return }` (SessionPersistenceCoordinator.swift) already no-ops identically whether or not
        // the `hasCompletedRestore` guard exists, so that ordering couldn't tell the two apart. A
        // real, reconcilable row makes `hasCompletedRestore` the ONLY thing stopping the wake here.
        await store.setStubbedSnapshot(
            makeSnapshot(state: .focus(remaining: .seconds(1500)), capturedAt: clock.now)
        )

        // A wake fires before any restore has ever run — `hasCompletedRestore` is still false.
        await coordinator.realignAfterWake()
        if case .idle = controller.state {} else {
            Issue.record("a wake before restore has completed must have no effect at all, got \(controller.state)")
        }
        #expect(await store.savedSnapshots.isEmpty, "an early wake must not write anything either")

        // restore() reconciles the SAME retained snapshot the inert wake was denied.
        clock.advance(by: .seconds(300))
        await coordinator.restore()

        guard case .focus(let afterRestore) = controller.state else {
            Issue.record("restore() must reconcile the retained session on its own, got \(controller.state)")
            return
        }
        #expect(afterRestore == .seconds(1200), "restore()'s own reconcile must reflect the elapsed time")
        #expect(await store.noticesOnWrites.contains(.restoreBanner), """
            the Engineer must be told a session was resumed — restore()'s own reconcile now delivers \
            this confirmation unaided, since a wake can no longer apply it first
            """)
        withExtendedLifetime(controller) {}
    }

    @Test("a second restore() call after a wake must not re-reconcile and re-write over it (round 14, F148)")
    func restoreCalledTwiceDoesNotReopenTheIdleClobberWindow() async throws {
        let clock = TestClock()
        // A long tickInterval (precedent: caseCrossingTickDuringWakeReadSuppressesReconcile)
        // keeps the real-time tick loop from firing between the round-15 clock advance and the
        // second restore() call — a stray tick would otherwise recompute the same 1140s the
        // assertion below attributes to a missing guard (round 16, F157).
        let controller = SessionController(clock: clock, tickInterval: .seconds(3600))
        let store = DelayedSessionStoring()
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)

        await store.setStubbedSnapshot(
            makeSnapshot(state: .focus(remaining: .seconds(1500)), capturedAt: clock.now)
        )

        // First call: the ordinary launch restore. `hasCompletedRestore` flips true on return.
        await coordinator.restore()
        guard case .focus = controller.state else {
            Issue.record("first restore() must reconcile the retained session, got \(controller.state)")
            return
        }

        // A wake settles the session further, entirely through the controlled-reconcile path —
        // `userCommandGeneration` never moves, exactly the condition that used to leave `restore()`
        // unable to tell a second call from its first (round 13, F146; round 14, F148).
        clock.advance(by: .seconds(300))
        await coordinator.realignAfterWake()
        guard case .focus(let afterWake) = controller.state else {
            Issue.record("the wake must reconcile the session, got \(controller.state)")
            return
        }
        #expect(afterWake == .seconds(1200))
        let writesAfterWake = await store.savedSnapshots.count

        // Advance the clock again before the second call (round 15, F155): the store double never
        // mutates `stubbedSnapshot` on write, so without this a second, un-guarded reconcile of the
        // same stale row against an UNCHANGED current time would coincidentally recompute the same
        // 1200s value the wake already left behind — the state assertion below would pass whether
        // or not the guard exists, leaving only the write-count assertion as real protection. With
        // the clock moved, an un-guarded reconcile recomputes a smaller remaining value instead.
        clock.advance(by: .seconds(60))

        // A second `restore()` call — `AppComposition` never issues one in production
        // (`FocusBarApp.swift`), but nothing before F148 stopped this call from re-reading the
        // store's now-stale row and re-reconciling over the wake's own settled state. It must now
        // be an unconditional no-op.
        await coordinator.restore()

        guard case .focus(let afterSecondRestore) = controller.state else {
            Issue.record("a second restore() call must not move the live session at all, got \(controller.state)")
            return
        }
        #expect(afterSecondRestore == .seconds(1200), """
            a second restore() call must not move the live session — an un-guarded reconcile of the \
            stale stub against the now-later clock would compute .seconds(1140) instead
            """)
        #expect(await store.savedSnapshots.count == writesAfterWake,
                "a second restore() call must not write anything — hasCompletedRestore is already true")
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
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)
        // A completed launch restore against a fresh install (nothing yet stubbed, so no write is
        // issued and `slowWrites`' single slot stays reserved for the start's write below) — sets
        // `hasCompletedRestore`, the precondition `realignAfterWake` now requires (F128); without
        // it wake no-ops and this test's own assertion would hold vacuously regardless of the drain
        // it claims to exercise.
        await coordinator.restore()

        await store.setStubbedSnapshot(makeSnapshot(state: .idle, capturedAt: clock.now))
        controller.start(focusDuration: .seconds(1500), title: "started just before a wake")
        // The transition write for `start` is chained and slow. Act once it is genuinely in flight.
        try #require(await store.waitUntilWriteBegins(), "the write under test never began")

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
        try #require(await store.waitUntilWriteBegins(), "the write under test never began")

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
    /// can only ever cost a duplicate, never a record (review 2026-08-06 round 7, F72).
    ///
    /// Ends the focus EARLY via `endFocus()` rather than `tick()` + `finishOvertime()` (round 9,
    /// F88/F89): the tick/overtime path chains a THIRD, intermediate plain-snapshot write (the
    /// `.focus → .overtime` transition) between the start and the completion, not two writes as an
    /// earlier version of this test's comment claimed — and that intermediate write shared
    /// `slowWrites`' counter with flush's own final write, so whichever of the two happened to win
    /// the race for chain-task #1's simultaneously-ready awaiters (flush's drain-await vs. the
    /// intermediate write's own internal `await previous.value`) claimed the "slow" slot, sometimes
    /// scrambling flush's own write into it instead — measured false-passing this test's mutation
    /// check ~1 run in 20. `endFocus()` completes directly from `.focus`, chaining exactly ONE
    /// write (the completion record) behind the start — nothing left to race for a slot, since the
    /// completion record uses `recordDelay`'s now-unconditional delay (see that property's doc),
    /// never `slowWrites`' shared counter at all. `slowWrites: 1` covers the start alone, so
    /// flush's own write (the only OTHER caller of the shared counter) is deterministically instant
    /// regardless of any resume-order tie-breaking.
    @Test("the exit flush drains a write chained DURING its own drain, not only the one it started with")
    func flushDrainsAWriteChainedDuringItsOwnDrain() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        let store = DelayedSessionStoring(
            writeDelay: .milliseconds(150), recordDelay: .milliseconds(50), slowWrites: 1
        )
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)

        controller.start(focusDuration: .seconds(1500), title: nil)
        // Write #1 (the start transition) is now chained and slow.
        try #require(await store.waitUntilWriteBegins(), "the write under test never began")

        // Deterministic handshake, not a guessed sleep (round 8, F81 — the 60 ms version of this
        // test measured false-passing roughly 1 run in 9 across independent verification runs).
        // `onDrainBegan` fires synchronously the instant flushBeforeExit's drain begins; by
        // construction (no suspension point between the hook and the drain's first `await`) flush
        // has, by the time this test resumes, already captured write #1 as its tail and is
        // suspended awaiting it — precisely the window this test needs to act inside.
        var flushing: Task<Void, Never>!
        // Bounded (review round 10, R10-F5): a drain that never begins fails this case in seconds
        // rather than tripping the suite limit and dropping the rest of the run from the summary.
        let drainBegan = await awaitCallback { resume in
            // Cleared from INSIDE the closure (round 10 of session-persistence, F125): since F100
            // the hook fires once per drain ITERATION, so a flush that loops would fire it again.
            // `awaitCallback`'s `resume` is one-shot, so a repeat fire cannot trap; clearing the
            // hook here also keeps later iterations from calling into this test at all.
            coordinator.onDrainBegan = { [weak coordinator] in
                coordinator?.onDrainBegan = nil
                resume()
            }
            flushing = Task { @MainActor in await coordinator.flushBeforeExit() }
        }
        try #require(drainBegan, "the exit flush's drain never began")
        coordinator.onDrainBegan = nil

        // End the focus early NOW — chaining write #2 (the completion record, and the ONLY other
        // write) directly behind write #1, which flush has already committed to awaiting without
        // having seen this one.
        controller.endFocus()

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
        //
        // Three callers share `applySnapshotWriteDelay`'s counter here (the start's write, flush's
        // own, the wake's). Under the MUTATION (F80's fix removed — flush never drains
        // `pendingWake`), flush's own write deterministically claims slot #2, not by winning an
        // unpredictable race (an earlier version of this comment argued exactly that hedge —
        // round 10, F123, restating the shared-budget error F88 was raised to correct): once both
        // flush and the wake resume from awaiting the start's write (slot #1), flush calls
        // `store.saveLiveSnapshot` directly, while the wake must first cross its OWN suspension
        // point — `freshestSnapshotForWake()`'s own `store.loadLiveSnapshot()` call — before it
        // can even attempt a write. Cited by function name, never a line number — the convention
        // `pendingWrite`'s own doc comment states in `SessionPersistenceCoordinator.swift`; a bare
        // `:534` here was already stale at the moment it was written (round 12, F141), and its
        // replacement cited a stale line number too (round 13, F143). That extra hop means flush
        // always reaches
        // `applySnapshotWriteDelay` first, claiming slot #2 (SLOW, its payload the pre-wake
        // `controller.snapshot()` — the wake hasn't reconciled anything yet at this instant) while
        // the wake's write becomes slot #3 (instant, past `slowWrites: 2`). So under the mutation
        // the wake's write lands FIRST — almost immediately — and flush's own slow write lands
        // ~100 ms later, overwriting it: `savedSnapshots.last`, at the moment flush returns (as soon
        // as its own write lands), is flush's stale pre-wake `.focus(1500)`, not the wake's fresh
        // realignment. That is what this case detects — not an unpredictable race, but a
        // deterministic ordering the suspension-point asymmetry guarantees.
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
        try #require(await store.waitUntilWriteBegins(), "the write under test never began")

        // Same handshake as F81's fix above: by the time this resumes, flush has already read
        // `pendingWake` (nil — no wake exists yet) and committed to awaiting the transition write.
        var flushing: Task<Void, Never>!
        // Bounded (review round 10, R10-F5): a drain that never begins fails this case in seconds
        // rather than tripping the suite limit and dropping the rest of the run from the summary.
        let drainBegan = await awaitCallback { resume in
            // Cleared from INSIDE the closure (round 10 of session-persistence, F125): since F100
            // the hook fires once per drain ITERATION, so a flush that loops would fire it again.
            // `awaitCallback`'s `resume` is one-shot, so a repeat fire cannot trap; clearing the
            // hook here also keeps later iterations from calling into this test at all.
            coordinator.onDrainBegan = { [weak coordinator] in
                coordinator?.onDrainBegan = nil
                resume()
            }
            flushing = Task { @MainActor in await coordinator.flushBeforeExit() }
        }
        try #require(drainBegan, "the exit flush's drain never began")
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
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)
        // A completed launch restore against a fresh install (nothing yet stubbed) — sets
        // `hasCompletedRestore`, the precondition `realignAfterWake` now requires (F128); without
        // it wake no-ops and the handshake below never fires.
        await coordinator.restore()

        // The retained focus from before the sleep — what the wake will read and realign across.
        await store.setStubbedSnapshot(
            makeSnapshot(state: .focus(remaining: .seconds(1500)), capturedAt: clock.now)
        )

        // No prior transition is needed here (round 8, F83). `flushBeforeExit`'s own guard 2
        // (`hasCompletedRestore || lastAttemptedSnapshot != nil`) is already satisfied by the
        // fresh-install restore above, via `hasCompletedRestore` — a different route than the one
        // this comment originally described (round 9, F105 / round 10, F111 both concerned an
        // earlier version of this note; since F128 requires a genuine restore before any wake can
        // run at all, that restore now satisfies guard 2 on its own, before the wake ever reads).
        // What is actually under test here is unrelated to guard 2: whether `flushBeforeExit`'s
        // combined drain (F80) awaits the in-flight `pendingWake` before writing, not racing ahead
        // of it.

        // The Mac sleeps 300s, then wakes — the wake's read begins.
        clock.advance(by: .seconds(300))
        let waking = Task { @MainActor in await coordinator.realignAfterWake() }
        // `atLeast: 2` — the fresh-install restore above was read #1; this waits for the WAKE's own
        // read specifically, not the earlier one a one-shot latch would have resolved on instead.
        try #require(await store.waitUntilLoadBegins(atLeast: 2), "the read under test never began")

        // The Engineer quits WHILE the wake's read is still in flight.
        await coordinator.flushBeforeExit()

        // Counted ABSOLUTELY, not against a baseline sampled before the flush (round 10, F110): at
        // this point in the setup NOTHING has been written yet (no prior transition — see the note
        // above), and the wake's own chained write lands INSIDE flushBeforeExit's drain, i.e. after
        // any such baseline would have been taken. So a `> countBeforeFlush` comparison was moved
        // 0→1 by the wake's write alone and passed even with flush's own write deleted outright —
        // exactly the ambiguity F90 raised, reintroduced by the fix for it. Two writes are owed here
        // and both must be present:
        //   #1 the wake's own realignment write (chained, drained by the flush)
        //   #2 flushBeforeExit's own final write
        // `>=`, not `==`: flush's loop legitimately reissues its write if either chain moved during
        // it (F100), so a third write is correct behaviour, not a failure.
        // Read once into a local: `#expect`'s message is a non-async autoclosure, so an `await`
        // cannot appear inside it.
        let writesAfterFlush = await store.savedSnapshots.count
        #expect(writesAfterFlush >= 2, """
            flushBeforeExit must itself have written before returning — durability at exit (spec §6) \
            is this function's own obligation, not something to fulfill only by coincidence of a \
            wake's write landing on its own. Expected the wake's write AND the flush's own; got \
            \(writesAfterFlush)
            """)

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
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)
        // A completed launch restore against a fresh install — sets `hasCompletedRestore`, the
        // precondition `realignAfterWake` now requires (F128).
        await coordinator.restore()

        await store.setStubbedSnapshot(makeSnapshot(state: .idle, capturedAt: clock.now))

        clock.advance(by: .seconds(300))
        let waking = Task { @MainActor in await coordinator.realignAfterWake() }
        // `atLeast: 2` — the fresh-install restore above was read #1; wait for the wake's own read.
        try #require(await store.waitUntilLoadBegins(atLeast: 2), "the read under test never began")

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

    /// F102 — F85's only regression test (above) seeds an IDLE stub and starts from an IDLE engine:
    /// exactly the sub-case a plain `TimerStateCase(controller.state) != .idle` check (with no
    /// generation counter at all) would ALSO catch, since the engine is non-idle only because of
    /// the live input. It leaves untested the case the guard's own doc says it exists FOR: wake's
    /// window commonly starts with a session ALREADY running, where "is the engine idle right now"
    /// cannot distinguish "was already running" from "started during the read". Here the Engineer
    /// CANCELS a focus that was already running before the wake's read began — the engine ends the
    /// read back at `.idle`, indistinguishable BY STATE ALONE from "the wake's own retained snapshot
    /// really was idle too" — so only the generation counter moving proves live input happened
    /// during this specific window (review 2026-08-06 round 9, F102).
    @Test("a focus running before the wake's read begins, but cancelled DURING it, must not be resurrected")
    func cancelDuringWakeReadIsNotResurrected() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        let store = DelayedSessionStoring(loadDelay: .milliseconds(120))
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)
        // A completed launch restore against a fresh install — sets `hasCompletedRestore`, the
        // precondition `realignAfterWake` now requires (F128).
        await coordinator.restore()

        // The retained pre-sleep row: the SAME focus that is about to be cancelled below.
        await store.setStubbedSnapshot(
            makeSnapshot(state: .focus(remaining: .seconds(1500)), capturedAt: clock.now)
        )

        // A focus already running BEFORE the wake's read begins — unlike F85's test above, which
        // starts from idle.
        controller.start(focusDuration: .seconds(1500), title: nil)

        clock.advance(by: .seconds(300))
        let waking = Task { @MainActor in await coordinator.realignAfterWake() }
        // `atLeast: 2` — the fresh-install restore above was read #1; wait for the wake's own read.
        try #require(await store.waitUntilLoadBegins(atLeast: 2), "the read under test never began")

        // The Engineer cancels DURING the wake's read — the engine returns to `.idle`, the same
        // case the retained pre-sleep snapshot would reconcile to if nothing had happened.
        controller.cancel()

        await waking.value

        if case .idle = controller.state {} else {
            Issue.record("""
                the cancelled session must not be resurrected by the wake's stale pre-sleep read; \
                got \(controller.state)
                """)
        }
        withExtendedLifetime(controller) {}
    }

    /// F91 — the live-input counter (a single `liveInputGeneration` then; `owedWriteGeneration` since
    /// round 10's F112 split it in two) was bumped unconditionally, before the transition/session
    /// early-out — so a ROUTINE TICK (same case, nothing owed) landing inside a wake's read counted
    /// as "live input happened during this window" exactly as genuine Engineer action would, and
    /// `performWakeRealignment` bailed out silently. The engine's own wall-clock `tick()` still
    /// keeps `controller.state` numerically correct on its own, which is what let this hide for a
    /// round — but flow 3 ("record any completed focus and advance the snapshot") never ran for
    /// that wake, so nothing new reached disk: a crash immediately afterward would restore from the
    /// stale pre-wake row (review 2026-08-06 round 9, F91).
    @Test("a routine tick during the wake's own read must not suppress the wake's write")
    func tickDuringWakeReadDoesNotSuppressWakeWrite() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        let store = DelayedSessionStoring(loadDelay: .milliseconds(120))
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)
        // A completed launch restore against a fresh install — sets `hasCompletedRestore`, the
        // precondition `realignAfterWake` now requires (F128); no write is issued (fresh install),
        // so the write count the test baselines below is unaffected.
        await coordinator.restore()

        await store.setStubbedSnapshot(
            makeSnapshot(state: .focus(remaining: .seconds(1500)), capturedAt: clock.now)
        )

        // A focus already running before the wake's read begins — the documented common shape:
        // wake's window usually starts non-idle, unlike restore's.
        controller.start(focusDuration: .seconds(1500), title: nil)

        clock.advance(by: .seconds(300))
        let waking = Task { @MainActor in await coordinator.realignAfterWake() }
        // `atLeast: 2` — the fresh-install restore above was read #1; wait for the wake's own read.
        try #require(await store.waitUntilLoadBegins(atLeast: 2), "the read under test never began")

        // `performWakeRealignment` drains the start's own transition write before reading, so by
        // the time the read has begun (the handshake above), that write has already landed.
        let countBeforeTick = await store.savedSnapshots.count

        // A ROUTINE TICK fires during the read — same case (`.focus`), no session emitted. It must
        // not be mistaken for live input that interrupts the realignment.
        controller.tick()

        await waking.value

        let countAfter = await store.savedSnapshots.count
        #expect(countAfter > countBeforeTick, """
            a routine tick during the wake's read must not suppress the wake's own write — flow 3 \
            still owes a fresh anchor on disk even though the engine's own tick already kept \
            in-memory state correct
            """)
        withExtendedLifetime(controller) {}
    }

    /// F129 — round 10's F112 split `owedWriteGeneration` (wake's question: "was a write owed
    /// during my read?") from `userCommandGeneration` (restore's question: "did the Engineer act?"),
    /// but only the `restore()` half was ever pinned by a test that fails when the wrong counter is
    /// read. The test directly above uses a SAME-CASE tick, which bumps NEITHER counter, so it
    /// cannot tell them apart — swapping `performWakeRealignment`'s guard to read
    /// `userCommandGeneration` instead of `owedWriteGeneration` left the entire 150-case suite green
    /// (review round 11, F129). This pins the discriminating case: a CASE-CROSSING tick genuinely
    /// owes a write (wake's question: yes) while being nobody's command (restore's question: no) —
    /// reading the wrong counter here would let the wake reconcile the stale pre-sleep row straight
    /// over the tick's own transition, reverting it and dropping the write flow 3 owes.
    @Test("a case-crossing tick during the wake's own read must suppress its stale reconcile")
    func caseCrossingTickDuringWakeReadSuppressesReconcile() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock, tickInterval: .seconds(3600))
        let store = DelayedSessionStoring(loadDelay: .milliseconds(120))
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)
        // A completed launch restore against a fresh install — sets `hasCompletedRestore`, the
        // precondition `realignAfterWake` now requires (F128).
        await coordinator.restore()

        // A session already running with only 10s left, so a single tick crosses into `.overtime`.
        controller.start(focusDuration: .seconds(10), title: nil)

        // The stale pre-sleep row wake will read — deliberately different from where the tick will
        // leave the live engine, so a wrongly-applied reconcile is visibly distinguishable.
        await store.setStubbedSnapshot(
            makeSnapshot(state: .focus(remaining: .seconds(1500)), capturedAt: clock.now)
        )

        clock.advance(by: .seconds(300))
        let waking = Task { @MainActor in await coordinator.realignAfterWake() }
        // `atLeast: 2` — the fresh-install restore above was read #1; wait for the wake's own read.
        try #require(await store.waitUntilLoadBegins(atLeast: 2), "the read under test never began")

        // A routine TIMER tick crosses `.focus` -> `.overtime` DURING the wake's read — genuinely
        // owed a write (wake's question), but not Engineer input (restore's question).
        clock.advance(by: .seconds(30))
        controller.tick()
        guard case .overtime = controller.state else {
            Issue.record("setup failed: the tick should have crossed into .overtime, got \(controller.state)")
            return
        }

        await waking.value

        guard case .overtime = controller.state else {
            Issue.record("""
                the wake must not have reconciled the stale pre-sleep row over the tick's own \
                transition, got \(controller.state)
                """)
            return
        }
        withExtendedLifetime(controller) {}
    }

    /// F100 — F80's fix drains both chains, but only ONCE, before `flushBeforeExit`'s own final
    /// write: that write is a real `await`, releasing the main actor for its duration with nothing
    /// watching `pendingWake`. A wake starting strictly DURING that final write — after the drain
    /// already returned — is never awaited, so flush can persist the un-realigned pre-wake state
    /// while the wake's own write is still outstanding when the process exits: F80's data loss, one
    /// statement later (review 2026-08-06 round 9, F100).
    @Test("a wake starting DURING the flush's own final write must still be awaited")
    func flushAwaitsAWakeThatStartsDuringItsOwnFinalWrite() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        // `loadDelay` pushes wake's own write to start well after flush's single (mutated) write
        // has already begun, and by a margin (50 ms) far wider than any scheduler tie-breaking —
        // without it, both writes are ~100 ms and start only microseconds apart, so under the
        // mutation whichever one's `Task.sleep` happens to elapse first is a near coin flip:
        // measured 4/5 catching the bug, 1/5 false-passing it (round 9, F100 self-correction).
        let store = DelayedSessionStoring(loadDelay: .milliseconds(50), writeDelay: .milliseconds(100))
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)

        // A completed restore against a fresh install — sets hasCompletedRestore, so flush's own
        // guard passes with nothing pending on either chain: the drain it runs first is a no-op,
        // and it falls straight through to its own final write.
        await coordinator.restore()

        // NOW seed the pre-sleep snapshot the wake will read.
        await store.setStubbedSnapshot(
            makeSnapshot(state: .focus(remaining: .seconds(1500)), capturedAt: clock.now)
        )

        let flushing = Task { @MainActor in await coordinator.flushBeforeExit() }
        // Flush's drain is a no-op (nothing pending), so this is flush's own final write —
        // the first (and, pre-fix, only) write it ever issues.
        try #require(await store.waitUntilWriteBegins(), "the write under test never began")

        // The wake fires NOW — strictly during flush's own final write, after its drain already
        // returned with nothing to await.
        clock.advance(by: .seconds(300))
        let waking = Task { @MainActor in await coordinator.realignAfterWake() }

        await flushing.value

        let latestWrite = await store.savedSnapshots.last
        guard case .focus(let remaining) = latestWrite?.state else {
            Issue.record("""
                flushBeforeExit must not persist a pre-wake state while a wake that started DURING \
                its own final write has not yet settled; got \(String(describing: latestWrite))
                """)
            return
        }
        #expect(remaining == .seconds(1200), """
            the retained session must reflect the wake's full realignment, not be reset by a \
            flush whose own final write raced ahead of a wake it never awaited
            """)

        await waking.value
        withExtendedLifetime(controller) {}
    }

    /// F120 — F100's fix has TWO halves, and the test above only exercises one of them.
    ///
    /// `flushBeforeExit`'s loop (a) RE-DRAINS after its own write, so it does not return while a
    /// wake is outstanding, and (b) RE-ISSUES the write, so the row it leaves behind is the settled
    /// state rather than the one it snapshotted before the wake existed. Half (a) is enough whenever
    /// the wake's own write happens to land last anyway — which is exactly the timing the test above
    /// creates (`loadDelay: 50 ms` pushes wake's write to 50→150 ms against flush's 0→100 ms), so
    /// deleting the re-issue leaves it green. Half (b) is the only defence when the ordering is
    /// reversed, and flush's own write is off-chain — `SessionStore` is an `actor` whose method
    /// bodies are synchronous, so flush's direct `saveLiveSnapshot` and the wake's *chained* write
    /// are concurrent on the store and their landing order is genuinely undefined.
    ///
    /// So this case inverts the timing: flush's own write is the SLOW one (`slowWrites: 1` makes
    /// only the first snapshot write linger) and the wake's is instant, so the stale pre-wake row
    /// lands LAST unless flush supersedes it. Without the re-issue the retained row is the `.idle`
    /// state flush captured before the wake — the Engineer's whole restored session lost at exit,
    /// AC-02's desync in its most severe form (review 2026-08-06 round 10, F120).
    @Test("flushBeforeExit must SUPERSEDE its own stale write, not merely await the wake")
    func flushReissuesItsWriteWhenAWakeSettledDuringIt() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        // Only the FIRST snapshot write lingers. Ordering below makes that flush's own write; the
        // wake's is instant, so the stale row would land last if flush never reissued it.
        // `loadDelay: .zero` (the default) keeps the wake's whole read+reconcile+write inside
        // flush's 200 ms write window.
        let store = DelayedSessionStoring(writeDelay: .milliseconds(200), slowWrites: 1)
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)

        // A completed restore against a fresh install — sets `hasCompletedRestore` so flush's own
        // guard passes, and writes NOTHING (the fresh-install branch returns before any write), so
        // the `slowWrites: 1` budget is still unspent when flush's own write claims it.
        await coordinator.restore()
        #expect(await store.savedSnapshots.isEmpty,
                "setup precondition: the fresh-install restore must not have consumed the slow-write budget")

        // NOW seed the pre-sleep row the wake will read and realign across.
        await store.setStubbedSnapshot(
            makeSnapshot(state: .focus(remaining: .seconds(1500)), capturedAt: clock.now)
        )

        let flushing = Task { @MainActor in await coordinator.flushBeforeExit() }
        // Flush's drain is a no-op (nothing pending), so this handshake catches flush's OWN write —
        // the slow one. The engine is still idle here, so the row it is writing says `.idle`.
        try #require(await store.waitUntilWriteBegins(), "the write under test never began")

        // The wake fires during that slow write and settles completely inside it: read (instant),
        // reconcile to `.focus(1200)`, and its own instant write.
        clock.advance(by: .seconds(300))
        let waking = Task { @MainActor in await coordinator.realignAfterWake() }
        await waking.value

        await flushing.value

        // The row the NEXT launch would read back. Under a re-drain-only fix this is flush's stale
        // `.idle` snapshot, which landed after the wake's.
        let latestWrite = await store.savedSnapshots.last
        guard case .focus(let remaining) = latestWrite?.state else {
            Issue.record("""
                flushBeforeExit's own stale write must not be the last thing on disk — it has to be \
                superseded by a fresh write against the state the wake settled to; \
                got \(String(describing: latestWrite))
                """)
            return
        }
        #expect(remaining == .seconds(1200), """
            the retained session must reflect the wake's realignment (1500 - 300), not the state \
            flush snapshotted before the wake it later awaited
            """)
        withExtendedLifetime(controller) {}
    }

    /// F127 — the live-input early return in `restore()` gave up on the snapshot it had just read
    /// without ever reconciling it. When that snapshot describes a focus that finished while the app
    /// was closed (AC-04's exact shape: overtime off, planned length passed), the `FocusSession`
    /// `reconcile` would have emitted for it never happens — and the Engineer's own racing command
    /// then chains its own write, which overwrites the single retained row via `upsertSnapshotRow`.
    /// The completed focus is gone: no crash, no notice, nothing in history (review round 11, F127).
    @Test("a focus completed while closed is still recorded even when a command races the restore read (AC-04)")
    func completedWhileClosedSurvivesARacingCommand() async throws {
        let clock = TestClock(now: Date(timeIntervalSince1970: 1_700_010_000))
        let controller = SessionController(clock: clock)
        let store = DelayedSessionStoring(loadDelay: .milliseconds(150))
        // Overtime OFF, planned 1500s, captured 2000s before "now" — the focus finished while
        // closed, exactly AC-04's scenario (mirrors
        // SessionPersistenceCoordinatorTests.completedWhileClosedIsRecorded).
        await store.setStubbedSnapshot(Snapshot(
            schemaVersion: TimerEngine.currentSchemaVersion,
            state: .focus(remaining: .seconds(1500)),
            latched: LatchedSettings(
                focusDuration: .seconds(1500), shortBreakDuration: .seconds(300),
                longBreakDuration: .seconds(900), focusesBeforeLongBreak: 4, overtimeEnabled: false
            ),
            cycle: Cycle(currentSegment: .focus, longBreakTally: 0, position: .focusPhase),
            capturedAt: Date(timeIntervalSince1970: 1_700_008_000),
            title: "deep-work block"
        ))
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)

        let restoring = Task { @MainActor in await coordinator.restore() }
        try #require(await store.waitUntilLoadBegins(), "the read under test never began")

        // The Engineer starts a brand-new focus before the read lands — live input wins the live
        // session, but the retained snapshot's own completed focus must still reach history.
        controller.start(focusDuration: .seconds(1500), title: "started during launch")

        await restoring.value

        let recorded = await store.recordedSessions
        #expect(recorded.count == 1, """
            the focus that completed while the app was closed must still be recorded even though \
            the Engineer's own command won the live session — nothing else records it once the \
            racing command's own write overwrites the single retained row
            """)
        #expect(recorded.first?.title == "deep-work block")

        guard case .focus(let remaining) = controller.state else {
            Issue.record("the Engineer's own live session must be untouched, got \(controller.state)")
            return
        }
        #expect(remaining == .seconds(1500), "the Engineer's own command must still win the live session")

        // F136 — the two assertions above don't discriminate `advancingTo: advanced` from
        // `advancingTo: snapshot` at the coordinator's write site: this scenario's stale read
        // snapshot happens to have the SAME `.focus(1500)` remaining as the Engineer's live session,
        // so neither `recorded`'s count/title nor `controller.state` would catch a regression that
        // persisted the stale pre-quit row instead of the Engineer's actual live one. The title
        // differs, so it does discriminate: only `advanced == controller.snapshot()` carries
        // "started during launch" onto disk (review round 12, F136).
        let latestWrite = await store.savedSnapshots.last
        #expect(latestWrite?.title == "started during launch", """
            the persisted live snapshot must be the Engineer's own live session, not the stale \
            pre-quit row `restore()` read — a swap of `advancingTo: advanced` for \
            `advancingTo: snapshot` would silently desync disk from the Engineer's actual session, \
            risking a wrong AC-01 restore on the next relaunch
            """)
        withExtendedLifetime(controller) {}
    }

    /// F128 — a wake racing before a launch `restore()`'s own read completes could reconcile an
    /// incompatible-version row itself, correctly reset it to idle, and silently (AC-02) overwrite it
    /// with a fresh valid one — before `restore()`'s own read, which samples the row at completion,
    /// ever gets to see the bytes that made it unrestorable. `restore()` then reads back a valid,
    /// idle row and concludes nothing was wrong: AC-05's "exactly one notice... once per unrestorable
    /// snapshot" is never shown, and the incompatible row that would have proven it necessary is
    /// already gone from disk, so no later launch re-queues it either (review round 11, F128).
    @Test("a wake racing before restore's read completes must not erase AC-05's evidence")
    func wakeRacingRestoreReadDoesNotEraseUnrestorableEvidence() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        // `slowReads: 1` — only restore's read (issued first) is slow; the wake's read, issued once
        // restore's is already in flight, returns instantly, so the wake's reconcile+write land
        // well before restore's read resumes. `samplesRowAtCompletion: true` — restore's read
        // samples the row AT COMPLETION, the physically-realistic choice for a case whose premise
        // is a write landing strictly after the read began (see that flag's own doc).
        let store = DelayedSessionStoring(
            loadDelay: .milliseconds(150), slowReads: 1, samplesRowAtCompletion: true
        )
        // An incompatible-version row — AC-05's exact shape.
        await store.setStubbedSnapshot(makeSnapshot(
            schemaVersion: TimerEngine.currentSchemaVersion + 1,
            state: .focus(remaining: .seconds(1500)),
            capturedAt: clock.now
        ))
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)

        let restoring = Task { @MainActor in await coordinator.restore() }
        try #require(await store.waitUntilLoadBegins(), "the read under test never began")

        // The Mac wakes while restore's own read is still outstanding.
        let waking = Task { @MainActor in await coordinator.realignAfterWake() }
        await waking.value
        await restoring.value

        #expect(await store.noticesOnWrites.contains(.unrestorableState), """
            the incompatible-version snapshot restore() read must still be reported to the Engineer \
            as reset, even though a racing wake reconciled — and silently overwrote — the same row \
            first
            """)
        withExtendedLifetime(controller) {}
    }
}
