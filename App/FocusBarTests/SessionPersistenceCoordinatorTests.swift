import Testing
import Foundation
import AppKit
import SwiftData
import FocusCore
import FocusData
@testable import FocusBar

/// A call-recording double for SessionStoring — proves what the coordinator does, not what a
/// real store does (that's Packages/FocusData's own suite, T5).
actor SpySessionStoring: SessionStoring {
    private(set) var savedSnapshots: [Snapshot] = []
    private(set) var recordedSessions: [(FocusSession, Snapshot)] = []
    /// Review round 3, R3-F1/T-F3: records every `updateSessionTitle` call so a test can prove it
    /// was actually made, and with what. When this was added the port carried a default no-op that
    /// every other spy silently absorbed the call into; R4-F3 removed that default, so every
    /// conformer now implements the method itself.
    private(set) var updatedTitles: [(String, UUID)] = []
    private(set) var noticeChanges: [(PendingNotice, Bool)] = []
    /// Notices that rode along *inside* a write call (ADR-0005's one-transaction contract), as
    /// opposed to `noticeChanges`, which records standalone setNoticePending calls.
    private(set) var noticesOnWrites: [PendingNotice] = []
    /// Every store mutation in order, so a test can assert how MANY writes a path issued.
    private(set) var writeLog: [String] = []
    /// Counts every write ATTEMPT, incremented before `shouldThrowOnWrite` is consulted — so a
    /// FAILING write is still observable (review round 5, R5-F10). `writeLog` cannot serve that
    /// purpose: it is appended only on the success path, so a test asserting "nothing followed the
    /// failed write" has no way to prove the failed write itself ever ran.
    private(set) var writeAttempts = 0
    var stubbedSnapshot: Snapshot?
    var stubbedHistory = HistoryLoadResult(sessions: [], hadDamagedRecords: false)
    var shouldThrowOnWrite = false
    var stubbedLoadError: Error?
    /// An unwritable volume fails the notice write too — the state AC-10 exists for.
    var shouldThrowOnNoticeWrite = false
    /// A history READ failure, which must not be mistaken for a write failure (F08).
    var stubbedHistoryError: Error?
    private(set) var noticeWriteAttempts = 0
    /// Artificial delay before `recordCompletedFocus` records the write — lets a test observe
    /// that the fan-out to secondary observers (T7) waits for the write to actually land, not
    /// just for the write call to be issued.
    var writeDelay: Duration = .zero

    struct Failure: Error {}
    struct UnreadableSnapshot: Error {}

    func loadLiveSnapshot() async throws -> Snapshot? {
        if let stubbedLoadError { throw stubbedLoadError }
        return stubbedSnapshot
    }

    func saveLiveSnapshot(_ snapshot: Snapshot, markingPending notice: PendingNotice?) async throws {
        if writeDelay > .zero { try? await Task.sleep(for: writeDelay) }
        writeAttempts += 1
        if shouldThrowOnWrite { throw Failure() }
        savedSnapshots.append(snapshot)
        if let notice { noticesOnWrites.append(notice) }
        writeLog.append("saveLiveSnapshot(notice: \(notice.map(String.init(describing:)) ?? "nil"))")
    }

    func recordCompletedFocus(
        _ session: FocusSession,
        advancingTo snapshot: Snapshot,
        markingPending notice: PendingNotice?
    ) async throws {
        if writeDelay > .zero { try? await Task.sleep(for: writeDelay) }
        writeAttempts += 1
        if shouldThrowOnWrite { throw Failure() }
        recordedSessions.append((session, snapshot))
        if let notice { noticesOnWrites.append(notice) }
        writeLog.append("recordCompletedFocus(notice: \(notice.map(String.init(describing:)) ?? "nil"))")
    }

    func loadHistory() async throws -> HistoryLoadResult {
        if let stubbedHistoryError { throw stubbedHistoryError }
        return stubbedHistory
    }

    func setNoticePending(_ notice: PendingNotice, _ isPending: Bool) async throws {
        noticeWriteAttempts += 1
        if shouldThrowOnNoticeWrite { throw Failure() }
        noticeChanges.append((notice, isPending))
        writeLog.append("setNoticePending(\(notice), \(isPending))")
    }

    func pendingNotices() async throws -> Set<PendingNotice> {
        var latest: [PendingNotice: Bool] = [:]
        for notice in noticesOnWrites { latest[notice] = true }
        for (notice, isPending) in noticeChanges { latest[notice] = isPending }
        return Set(latest.filter(\.value).map(\.key))
    }

    var shouldThrowOnUpdateTitle = false

    /// A hold on title writes, with a begin flag (review round 7, R7-F6) — so a test can act while a
    /// title write is genuinely in flight rather than guessing when it started. The hold itself is
    /// what lets a test prove a later write QUEUED behind this one rather than overtaking it.
    ///
    /// The begin signal is a flag a test POLLS with a bound (`eventually`), not a continuation it
    /// awaits (review round 8, R8-F5). Round 7 shipped an unbounded `waitUntilTitleWriteBegins()`
    /// continuation: with the wake title-write branch deleted (mutation M13) no title write ever
    /// began, the await never returned, `make test` ran 753 s until killed, and the restarted host's
    /// summary hid the failure. A regression in the code under test must fail the test, not stall it.
    private var holdsTitleWrites = false
    private(set) var titleWriteHasBegun = false
    private var heldTitleWrite: CheckedContinuation<Void, Never>?
    private var titleWriteReleasedEarly = false

    func holdTitleWritesUntilReleased() { holdsTitleWrites = true }

    func releaseTitleWrite() {
        holdsTitleWrites = false
        guard let held = heldTitleWrite else { titleWriteReleasedEarly = true; return }
        heldTitleWrite = nil
        held.resume()
    }

    func updateSessionTitle(_ title: String, for sessionID: UUID) async throws {
        titleWriteHasBegun = true
        if holdsTitleWrites, !titleWriteReleasedEarly {
            await withCheckedContinuation { heldTitleWrite = $0 }
        }
        if shouldThrowOnUpdateTitle { throw Failure() }
        updatedTitles.append((title, sessionID))
        writeLog.append("updateSessionTitle")
    }

    func setStubbedSnapshot(_ snapshot: Snapshot?) { stubbedSnapshot = snapshot }
    func setStubbedHistory(_ history: HistoryLoadResult) { stubbedHistory = history }
    func setStubbedLoadError(_ error: Error?) { stubbedLoadError = error }
    func setShouldThrowOnWrite(_ value: Bool) { shouldThrowOnWrite = value }
    func setShouldThrowOnNoticeWrite(_ value: Bool) { shouldThrowOnNoticeWrite = value }
    func setStubbedHistoryError(_ error: Error?) { stubbedHistoryError = error }
    func setWriteDelay(_ value: Duration) { writeDelay = value }
    func setShouldThrowOnUpdateTitle(_ value: Bool) { shouldThrowOnUpdateTitle = value }
}

/// T6's settings-write double — mirrors `SpySessionStoring`'s shape, scoped to the two
/// `SettingsStoring` methods.
actor SpySettingsStoring: SettingsStoring {
    private(set) var savedSettings: [AppSettings] = []
    var stubbedSettings: AppSettings?
    var shouldThrowOnWrite = false
    var shouldThrowOnRead = false
    /// Artificial delay before `saveSettings` records the write — lets a test observe the write
    /// still in flight (review 2026-08-22, F12's close-commit race).
    var writeDelay: Duration = .zero

    struct Failure: Error {}

    func loadSettings() async throws -> AppSettings? {
        if shouldThrowOnRead { throw Failure() }
        return stubbedSettings
    }
    func saveSettings(_ settings: AppSettings) async throws {
        if writeDelay > .zero { try? await Task.sleep(for: writeDelay) }
        if shouldThrowOnWrite { throw Failure() }
        savedSettings.append(settings)
    }

    func setShouldThrowOnWrite(_ value: Bool) { shouldThrowOnWrite = value }
    func setShouldThrowOnRead(_ value: Bool) { shouldThrowOnRead = value }
    func setWriteDelay(_ value: Duration) { writeDelay = value }
}

@MainActor
@Suite("SessionPersistenceCoordinator — transition-write path")
struct SessionPersistenceCoordinatorTests {

    @Test("a sequence of ticks within one state case triggers zero store writes")
    func ticksWithinOneCaseWriteNothing() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        let store = SpySessionStoring()
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)

        controller.start(focusDuration: .seconds(1500), title: nil)
        try await Task.sleep(for: .milliseconds(20))
        let countAfterStart = await store.savedSnapshots.count

        for _ in 0..<5 {
            clock.advance(by: .seconds(1))
            controller.tick()
        }
        try await Task.sleep(for: .milliseconds(20))

        let countAfterTicks = await store.savedSnapshots.count
        #expect(countAfterTicks == countAfterStart, "same-case ticks must not trigger additional writes")
    }

    @Test("a case-crossing transition triggers exactly one write")
    func caseTransitionWritesOnce() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        let store = SpySessionStoring()
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)

        controller.start(focusDuration: .seconds(1500), title: nil)
        try await Task.sleep(for: .milliseconds(20))

        controller.pause()
        try await Task.sleep(for: .milliseconds(20))

        let saved = await store.savedSnapshots.count
        #expect(saved == 2, "start (idle->focus) and pause (focus->paused) are two distinct transitions")
    }

    @Test("a command emitting a FocusSession triggers the combined record-and-advance write, not a plain snapshot write")
    func emittedRecordUsesCombinedWrite() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        let store = SpySessionStoring()
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)

        controller.start(focusDuration: .seconds(1500), title: "deep-work block")
        try await Task.sleep(for: .milliseconds(20))

        clock.advance(by: .seconds(1600)) // past the deadline; overtime is on by MVP defaults
        controller.tick()
        try await Task.sleep(for: .milliseconds(20))

        controller.finishOvertime()
        try await Task.sleep(for: .milliseconds(20))

        let recorded = await store.recordedSessions
        #expect(recorded.count == 1)
        #expect(recorded.first?.0.title == "deep-work block")
    }
}

@MainActor
@Suite("SessionPersistenceCoordinator — restore on launch and damaged history (flows 1, 5)")
struct SessionPersistenceCoordinatorRestoreTests {

    @Test("a readable, non-idle retained snapshot restores via reconcile, applied verbatim, and queues the restore banner (AC-01, AC-09)")
    func restoresNonIdleSnapshotAndQueuesBanner() async throws {
        let clock = TestClock(now: Date(timeIntervalSince1970: 1_700_001_000))
        let controller = SessionController(clock: clock)
        let store = SpySessionStoring()
        // Retained 500s ago, 1500s focus, overtime on → 1000s remaining now.
        await store.setStubbedSnapshot(makeSnapshot(
            state: .focus(remaining: .seconds(1500)),
            capturedAt: Date(timeIntervalSince1970: 1_700_000_500)
        ))
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)

        await coordinator.restore()

        if case .focus(let remaining) = controller.state {
            #expect(remaining.asTestSeconds == 1000)
        } else {
            Issue.record("expected .focus, got \(controller.state)")
        }
        // Asserted as the *outcome* (which notices are pending), not as "a setNoticePending call
        // happened" — since F07 the banner rides inside the restore write itself (ADR-0005).
        let pending = try await store.pendingNotices()
        #expect(pending.contains(.restoreBanner))
        #expect(!pending.contains(.unrestorableState))
    }

    @Test("a retained idle snapshot restores silently — no banner (AC-07)")
    func idleSnapshotRestoresSilently() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        let store = SpySessionStoring()
        await store.setStubbedSnapshot(makeSnapshot(state: .idle))
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)

        await coordinator.restore()

        let notices = await store.noticeChanges
        #expect(!notices.contains { $0.1 == true }, "an idle restore is unremarkable — no notice of any kind")
    }

    @Test("a focus that completed while closed is recorded exactly once, and the app rests at the following state (AC-04)")
    func completedWhileClosedIsRecorded() async throws {
        let clock = TestClock(now: Date(timeIntervalSince1970: 1_700_010_000))
        let controller = SessionController(clock: clock)
        let store = SpySessionStoring()
        // Overtime OFF, planned 1500s, captured 2000s ago → the focus finished while closed.
        await store.setStubbedSnapshot(Snapshot(
            schemaVersion: 1,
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

        await coordinator.restore()

        let recorded = await store.recordedSessions
        #expect(recorded.count == 1)
        #expect(recorded.first?.0.title == "deep-work block")
    }

    @Test("an undecodable snapshot resets to idle and queues the unrestorable-state notice, history untouched (AC-05)")
    func undecodableSnapshotQueuesUnrestorableNotice() async throws {
        let controller = SessionController(clock: TestClock())
        let store = SpySessionStoring()
        await store.setStubbedLoadError(SpySessionStoring.UnreadableSnapshot())
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)

        await coordinator.restore()

        if case .idle = controller.state {} else { Issue.record("expected idle after an unreadable snapshot") }
        // Outcome, not mechanism: since F04 the notice rides in the write that RESETS the
        // unreadable row, so there is no standalone setNoticePending call to look for.
        #expect(try await store.pendingNotices().contains(.unrestorableState))
        #expect(await store.recordedSessions.isEmpty)
    }

    @Test("a schema-version mismatch queues the unrestorable notice, not the restore banner, even though the bytes decoded fine")
    func versionMismatchIsUnrestorable() async throws {
        let controller = SessionController(clock: TestClock())
        let store = SpySessionStoring()
        await store.setStubbedSnapshot(makeSnapshot(schemaVersion: 999, state: .focus(remaining: .seconds(1000))))
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)

        await coordinator.restore()

        let pending = try await store.pendingNotices()
        #expect(pending.contains(.unrestorableState))
        #expect(!pending.contains(.restoreBanner))
    }

    @Test("a history with damaged records queues the damaged-history notice, independent of the snapshot's own outcome (AC-05b)")
    func damagedHistoryQueuesItsOwnNotice() async throws {
        let controller = SessionController(clock: TestClock())
        let store = SpySessionStoring()
        await store.setStubbedSnapshot(makeSnapshot(state: .idle))
        await store.setStubbedHistory(HistoryLoadResult(sessions: [makeFocusSession()], hadDamagedRecords: true))
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)

        await coordinator.restore()

        let notices = await store.noticeChanges
        #expect(notices.contains { $0.0 == .damagedHistory && $0.1 == true })
    }
}

extension Duration {
    var asTestSeconds: Double {
        Double(components.seconds) + Double(components.attoseconds) / 1e18
    }
}

/// Review round 3: R3-F1/T-F3 found round 2's R2-F3 fix (`updateSessionTitle`) executed by zero
/// tests — the port's default no-op extension meant `SpySessionStoring` silently absorbed the call
/// with nothing to observe, so the whole fix was deletable with the gate green.
/// `SessionControllerIntentInheritanceTests` only ever asserted `displayedIntent` (the on-screen
/// overlay); these tests assert the outcome AC-14 actually promises — the record itself.
///
/// `.timeLimit` (review round 8, R8-F5) because `wakeTitleWriteQueuesACommandWriteBehindItOnTheChain`
/// holds a store write open on a continuation; its begin wait is bounded, but the release path is
/// the test's own, and a hang in a suite with no limit stalls the whole gate instead of failing it.
@MainActor
@Suite("SessionPersistenceCoordinator — chained-intent persistence onto the record (review round 2 R2-F3, round 3 R3-F1/S2-F1)", .timeLimit(.minutes(1)))
struct SessionPersistenceCoordinatorChainedIntentTests {

    private func makeCommitted(autoStartEnabled: Bool) -> AppSettings {
        AppSettings(
            focusDuration: .seconds(1), shortBreakDuration: .seconds(1),
            longBreakDuration: .seconds(1), focusesBeforeLongBreak: 4,
            overtimeEnabled: false, autoStartEnabled: autoStartEnabled
        )
    }

    @Test("a chained focus's inherited intent is persisted onto ITS OWN stored record, not merely displayed (AC-14)")
    func chainedFocusPersistsInheritedIntentOntoItsOwnRecord() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        controller.applyCommittedSettings(makeCommitted(autoStartEnabled: true), isLaunchSeed: true)
        let store = SpySessionStoring()
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)

        controller.start(focusDuration: .seconds(1), title: "write the report")
        clock.advance(by: .seconds(1))
        controller.tick() // focus completes; auto-start chains straight into the break
        try await Task.sleep(for: .milliseconds(30))

        clock.advance(by: .seconds(1))
        controller.tick() // break completes; auto-start chains straight into the next (chained) focus
        try await Task.sleep(for: .milliseconds(30))

        guard case .focus = controller.state else {
            Issue.record("expected the chained focus to be running, got \(controller.state)")
            return
        }

        clock.advance(by: .seconds(1))
        controller.tick() // the CHAINED focus itself completes
        try await Task.sleep(for: .milliseconds(30))

        let recorded = await store.recordedSessions
        // `#require`, not `#expect`, before `recorded[1]` (review round 8, R8-F8 — R7-F8's class):
        // a non-fatal check followed by indexing crashes the test host on failure and loses the run.
        try #require(recorded.count == 2, "the manual focus and the chained focus each record their own session")
        let chainedSession = recorded[1].0
        #expect(chainedSession.title == nil, "sanity: the engine itself clears the chained session's own title (Transitions.swift)")

        let updatedTitles = await store.updatedTitles
        #expect(
            updatedTitles.contains { $0.0 == "write the report" && $0.1 == chainedSession.id },
            "the chained session's OWN record must be updated with the inherited intent via updateSessionTitle — this is the persisted outcome AC-14 promises, not merely SessionController.displayedIntent"
        )
    }

    /// The reconcile path where a chained intent is live is wake, where the process (and
    /// `controller`) never goes away. `restore()` HAD a copy of the same branch until review round 7
    /// (R7-F6) deleted it as dead — a genuine relaunch always gets a brand-new `SessionController`,
    /// so `controller.inheritedIntentToRecord` was unconditionally `nil` there; `restore()`'s own
    /// comment now records the removal. When round 6 wrote this test, neither copy of the
    /// `chainedThrowing { performTitleWrite(...) }` block had been executed by any test —
    /// `chainedFocusPersistsInheritedIntentOntoItsOwnRecord` above drives the LIVE call site only
    /// (review round 6, R6-F6; tense corrected, round 8, R8-F6). This drives the chained focus's completion through
    /// `coordinator.realignAfterWake()` instead of `controller.tick()`, so the write comes from the
    /// reconcile branch `66a414a` wrapped in `chainedThrowing` per R5-F5. Deleting that branch turns
    /// this red. Unwrapping the `chainedThrowing` does NOT (corrected, review round 7, R7-F6 — round
    /// 6 claimed it did): the bare write still finishes before `realignAfterWake()` returns. The
    /// chain link is pinned separately, by
    /// `wakeTitleWriteQueuesACommandWriteBehindItOnTheChain` below.
    @Test("a chained focus completed during a WAKE reconcile still persists its inherited intent onto its own record (AC-14, review round 6 R6-F6)")
    func chainedFocusCompletedAtWakePersistsInheritedIntentOntoItsOwnRecord() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        controller.applyCommittedSettings(makeCommitted(autoStartEnabled: true), isLaunchSeed: true)
        let store = SpySessionStoring()
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)
        await coordinator.restore() // fresh install: sets hasCompletedRestore, required by realignAfterWake

        controller.start(focusDuration: .seconds(1), title: "write the report")
        clock.advance(by: .seconds(1))
        controller.tick() // focus completes; auto-start chains straight into the break
        try await Task.sleep(for: .milliseconds(30))
        clock.advance(by: .seconds(1))
        controller.tick() // break completes; auto-start chains into the next (chained) focus
        try await Task.sleep(for: .milliseconds(30))

        guard case .focus = controller.state else {
            Issue.record("expected the chained focus to be running, got \(controller.state)")
            return
        }
        // `inheritedIntentToRecord` is valid only for the synchronous callback of the transition
        // that completes a chained focus (its own doc) — it is nil right now, and only becomes
        // "write the report" once wake's `reconcile()` below discovers the chained focus itself
        // completed. `inheritedIntent` (the carried-forward value feeding it) is private, so there
        // is nothing else to assert here before wake runs.

        // The lid closes right after the chained focus starts — the disk holds exactly that state.
        await store.setStubbedSnapshot(controller.snapshot())
        // ...and reopens once the chained focus's own duration has fully elapsed, so wake's
        // reconcile (not a `tick()`) is what completes it — the process, and `controller`, never
        // went away, unlike a relaunch.
        clock.advance(by: .seconds(1))
        await coordinator.realignAfterWake()

        let recorded = await store.recordedSessions
        try #require(recorded.count == 2, "the manual focus and the wake-completed chained focus each record their own session — a break emits no FocusSession") // R8-F8
        let chainedSession = recorded[1].0
        #expect(chainedSession.title == nil, "sanity: the engine itself clears the chained session's own title")

        let updatedTitles = await store.updatedTitles
        #expect(
            updatedTitles.contains { $0.0 == "write the report" && $0.1 == chainedSession.id },
            "AC-14 must hold on the wake reconcile path too, not only the live one — a chained focus discovered complete at wake still needs its inherited intent persisted onto its own record"
        )
    }

    /// What `chainedThrowing` around wake's title write actually buys (review round 7, R7-F6). Not
    /// exit durability: `flushBeforeExit()` drains `pendingWake`, and the whole realignment —
    /// title write included — runs inside it, so a bare write is drained at ⌘Q either way. What the
    /// chain changes is ORDER: while the title write is on `pendingWrite`, a write the Engineer's
    /// next command owes links on BEHIND it (`attach`'s closure chains onto `pendingWrite`), instead
    /// of racing it against the store. Round 6's resolution asked for exactly this assertion; it was
    /// not added, and unwrapping the chain stayed green (mutation M12, executed).
    ///
    /// The title write is held open by the spy, and the test acts only after the spy's begin flag is
    /// set, so "in flight" is a fact, not a guess. Two waits are timed. The wait for that flag fails
    /// the test on timeout (R8-F5: it used to be an unbounded await that hung the gate). The poll
    /// for the Start Next write while the title write is held can only make the test WEAKER if too
    /// short — on the healthy path that write cannot run before release at all, so the poll simply
    /// times out.
    @Test("a command issued while wake's title write is in flight writes AFTER it — the title write is a link on the write chain (AC-14, review round 7 R7-F6)")
    func wakeTitleWriteQueuesACommandWriteBehindItOnTheChain() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        controller.applyCommittedSettings(makeCommitted(autoStartEnabled: true), isLaunchSeed: true)
        let store = SpySessionStoring()
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)
        await coordinator.restore()

        // Same path as `chainedFocusCompletedAtWakePersistsInheritedIntentOntoItsOwnRecord` above:
        // manual focus → break → chained focus, lid closes, wake completes the chained focus.
        controller.start(focusDuration: .seconds(1), title: "write the report")
        clock.advance(by: .seconds(1))
        controller.tick()
        try await Task.sleep(for: .milliseconds(30))
        clock.advance(by: .seconds(1))
        controller.tick()
        try await Task.sleep(for: .milliseconds(30))
        guard case .focus = controller.state else {
            Issue.record("expected the chained focus to be running, got \(controller.state)")
            return
        }
        await store.setStubbedSnapshot(controller.snapshot())
        clock.advance(by: .seconds(1))

        await store.holdTitleWritesUntilReleased()
        let wake = Task { await coordinator.realignAfterWake() }
        // Bounded (review round 8, R8-F5): with no title write at all — the M13 regression — this
        // must fail here, not park forever. Releasing first keeps a late-starting write from
        // leaving `wake` suspended on the hold after the test has returned.
        guard await eventually({ await store.titleWriteHasBegun }) else {
            await store.releaseTitleWrite()
            Issue.record("wake's realignment never began the chained focus's title write — the reconcile branch that persists the inherited intent did not run (AC-14)")
            return
        }
        let logBeforeCommand = await store.writeLog.count

        // Wake's reconcile leaves the completed chained focus awaiting its break (reconcile does not
        // auto-chain); the Engineer taps Start Next while the title write is still held.
        guard case .awaitingNext = controller.state else {
            Issue.record("sanity: wake's reconcile must leave the next segment awaiting, got \(controller.state)")
            await store.releaseTitleWrite()
            return
        }
        controller.startNext()

        let commandWroteWhileTitleHeld = await eventually(timeout: .milliseconds(200)) {
            await store.writeLog.count > logBeforeCommand
        }
        let logWhileTitleHeld = await store.writeLog
        #expect(
            !commandWroteWhileTitleHeld,
            "the Start Next write must wait for the in-flight title write — writing while it is held means the title write is not on the chain the command write links onto. Log: \(logWhileTitleHeld)"
        )

        await store.releaseTitleWrite()
        await wake.value
        let commandWrote = await eventually { await store.writeLog.count >= logBeforeCommand + 2 }
        #expect(commandWrote, "sanity: both the title write and the Start Next write must eventually land")

        let tail = Array(await store.writeLog.dropFirst(logBeforeCommand))
        #expect(
            tail == ["updateSessionTitle", "saveLiveSnapshot(notice: nil)"],
            "the title write must land first and the Start Next snapshot write after it — the order the transitions happened in, which is what the write chain exists to guarantee (F17)"
        )
    }

    @Test("a failed title-persist write is counted on the session failure counter, not silently swallowed (review round 3, R3-F8/S2-F1)")
    func failedTitlePersistIsCounted() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        controller.applyCommittedSettings(makeCommitted(autoStartEnabled: true), isLaunchSeed: true)
        let store = SpySessionStoring()
        await store.setShouldThrowOnUpdateTitle(true)
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)

        controller.start(focusDuration: .seconds(1), title: "write the report")
        clock.advance(by: .seconds(1))
        controller.tick()
        try await Task.sleep(for: .milliseconds(30))
        clock.advance(by: .seconds(1))
        controller.tick()
        try await Task.sleep(for: .milliseconds(30))
        clock.advance(by: .seconds(1))
        controller.tick() // the chained focus completes; its title-persist write throws
        try await Task.sleep(for: .milliseconds(30))

        #expect(
            coordinator.consecutiveFailures == 1,
            "a failed updateSessionTitle write must move the session counter, exactly like any other write this coordinator makes — CLAUDE.md: 'a write that bypassed it would be a failure nothing counts'"
        )
    }

    @Test("a title-persist write is never attempted against a session record the transition write itself failed to create")
    func titleWriteSkippedWhenTransitionWriteFails() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        controller.applyCommittedSettings(makeCommitted(autoStartEnabled: true), isLaunchSeed: true)
        let store = SpySessionStoring()
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)

        controller.start(focusDuration: .seconds(1), title: "write the report")
        clock.advance(by: .seconds(1))
        controller.tick()
        try await Task.sleep(for: .milliseconds(30))
        clock.advance(by: .seconds(1))
        controller.tick()
        try await Task.sleep(for: .milliseconds(30))

        let attemptsBefore = await store.writeAttempts
        await store.setShouldThrowOnWrite(true) // the chained focus's own recordCompletedFocus will now fail
        clock.advance(by: .seconds(1))
        controller.tick()

        // Positive barrier before a negative assertion (review round 5, R5-F10). A fixed sleep
        // followed only by `updatedTitles.isEmpty` passes VACUOUSLY if the transition write's Task
        // had not been scheduled yet — the title write is skipped simply because NOTHING has run.
        // `writeLog` cannot serve as the barrier here — `SpySessionStoring` throws BEFORE appending
        // to it — so the spy counts write ATTEMPTS separately. That proves the failing transition
        // write actually executed, which is what makes the negative assertion below meaningful.
        let failingWriteRan = await eventually { await store.writeAttempts > attemptsBefore }
        #expect(failingWriteRan, "the chained focus's failing transition write must have RUN before the negative assertion below means anything")

        #expect(
            await store.updatedTitles.isEmpty,
            "no row was ever created for the chained session, so updating its title must never be attempted"
        )
    }
}

/// Review round 3, S2-F2: `performEnrichmentWrite` used to report success even when the store had
/// silently fallen back to a non-durable in-memory container — reinstating F9/R2-F17's
/// false-success shape through a third door.
@MainActor
@Suite("SessionPersistenceCoordinator — enrichment writes against a non-durable store (review round 3, S2-F2)")
struct SessionPersistenceCoordinatorEnrichmentDurabilityTests {

    @Test("a note-attach that succeeds against a non-durable (in-memory-fallback) store still counts as a failure and warns the Engineer")
    func attachNoteAgainstNonDurableStoreCountsAsFailure() async throws {
        let store = SpySessionStoring()
        let enrichmentStore = SpySessionEnrichmentStoring()
        let coordinator = SessionPersistenceCoordinator(store: store, enrichmentStore: enrichmentStore)
        coordinator.markStoreNotDurable()

        let outcome = await coordinator.attachNote("done for today", to: UUID())

        #expect(outcome.isSaved == false, "a write the in-memory fallback silently accepted must not be reported as a genuine success — it will not survive quit (spec §7's zero-tolerance note-loss KPI)")
        #expect(
            outcome == .storeNotDurable,
            "the outcome must name the non-durable store specifically, not a generic failure — NotePromptModel resolves the prompt in memory for that case only (review round 4, R4-F2)"
        )
        #expect(coordinator.consecutiveEnrichmentWriteFailures == 1)
        await coordinator.refreshPendingNotice()
        #expect(coordinator.pendingNotice == .enrichmentWriteFailure)
        // Pinned verbatim (review round 6, R6-F13). Corrected round 7 (R7-F7): this used to say it
        // "mirrors .settingsWriteFailure's own copy assertion above" — there is none above, and the
        // nearest one, `NoticeBannerViewTests.writeFailureCopyNamesSessionAndDiffersFromSettingsFailure`,
        // checks what the settings copy SAYS, not its exact text. Verbatim is deliberate here:
        // two doc comments quote this string verbatim (docs/user-guide/notifications.md,
        // NotePromptModel.attachNote), and neither was pinned by any test: rewording it left both
        // stale with the gate green, which is exactly what happened to R5-F8's fix.
        #expect(
            NoticeBannerView.text(for: .enrichmentWriteFailure) == "Your note, task name, or sound setting couldn't be saved.",
            "the surfaced copy must match what the user guide and NotePromptModel.attachNote's doc both quote verbatim"
        )
    }

    /// Review round 4, R4-F12: the durability gate now runs BEFORE the operation, so a write that
    /// cannot be made durable never mutates the in-memory container either. Previously
    /// `removeTaskName` genuinely removed the entry and THEN reported failure, so the Settings
    /// list's follow-up refresh showed the name gone next to an "it didn't save" banner.
    @Test("a write against a non-durable store is never attempted, so the in-memory container is not silently mutated")
    func nonDurableWriteIsNotEvenAttempted() async throws {
        let store = SpySessionStoring()
        let enrichmentStore = SpySessionEnrichmentStoring()
        let coordinator = SessionPersistenceCoordinator(store: store, enrichmentStore: enrichmentStore)
        coordinator.markStoreNotDurable()

        let saved = await coordinator.removeTaskName("confidential project")

        #expect(saved == false)
        #expect(
            await enrichmentStore.removedNames.isEmpty,
            "the removal must not reach the store at all — running it first and then reporting failure left the entry visibly gone beside a failure banner"
        )
    }
}

/// Review round 3, S2-F6: a success on ANY of the four enrichment-write producers used to clear
/// the shared `.enrichmentWriteFailure` notice for a DIFFERENT, still-failing producer.
@MainActor
@Suite("SessionPersistenceCoordinator — per-producer enrichment failure tracking (review round 3, S2-F6)")
struct SessionPersistenceCoordinatorEnrichmentNoticeGranularityTests {

    @Test("a successful recordTaskName must not clear a still-standing mute-write failure's banner")
    func successOnOneProducerDoesNotMaskAnothersFailure() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        controller.applyCommittedSettings(AppSettings(
            focusDuration: .seconds(1), shortBreakDuration: .seconds(1),
            longBreakDuration: .seconds(1), focusesBeforeLongBreak: 4,
            overtimeEnabled: false, autoStartEnabled: false
        ), isLaunchSeed: true)
        let store = SpySessionStoring()
        let enrichmentStore = ThrowingMuteEnrichmentStoring()
        let coordinator = SessionPersistenceCoordinator(store: store, enrichmentStore: enrichmentStore)
        coordinator.attach(to: controller)

        let muteSucceeded = await coordinator.saveSoundMuted(true)
        #expect(muteSucceeded == false, "sanity: the mute write itself failed")
        await coordinator.refreshPendingNotice()
        #expect(coordinator.pendingSettingsNotice == .enrichmentWriteFailure, "sanity: the failure is showing before the unrelated success below")

        controller.start(focusDuration: .seconds(1), title: "deep-work block")
        clock.advance(by: .seconds(1))
        controller.tick() // a genuine completion, eligible for recordTaskName (AC-04) — recordTaskName itself no-ops successfully on this double
        try await Task.sleep(for: .milliseconds(30))

        await coordinator.refreshPendingNotice()
        #expect(
            coordinator.pendingSettingsNotice == .enrichmentWriteFailure,
            "the mute write is STILL unsaved — an unrelated successful recordTaskName must never silently clear its banner"
        )
    }
}

@MainActor
@Suite("SessionPersistenceCoordinator — wake realignment (flow 3)")
struct SessionPersistenceCoordinatorWakeTests {

    @Test("wake realigns silently — no notice is queued, unlike restore's banner")
    func wakeIsSilent() async throws {
        let clock = TestClock(now: Date(timeIntervalSince1970: 1_700_001_000))
        let controller = SessionController(clock: clock)
        let store = SpySessionStoring()
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)
        // A completed launch restore against a fresh install (nothing yet stubbed) — sets
        // `hasCompletedRestore`, the precondition `realignAfterWake` now requires (F128), matching
        // production: `restore()` always runs immediately at launch, well before any wake.
        await coordinator.restore()

        await store.setStubbedSnapshot(makeSnapshot(
            state: .focus(remaining: .seconds(1500)),
            capturedAt: Date(timeIntervalSince1970: 1_700_000_500)
        ))

        await coordinator.realignAfterWake()

        if case .focus(let remaining) = controller.state {
            #expect(remaining.asTestSeconds == 1000)
        } else {
            Issue.record("expected .focus, got \(controller.state)")
        }
        let notices = await store.noticeChanges
        #expect(!notices.contains { $0.1 == true }, "wake must queue no notice at all")
    }

    /// Review round 9, R9-F3: wake's reconcile records a manually titled focus it discovers complete
    /// into recent-task history — `performWakeRealignment`'s `.taskNameRecord` write, the wake copy
    /// of the write R2-F4 added to both reconcile paths. Round 3 pinned `restore()`'s copy
    /// (`reconciledCompletionFiresNeitherNotifierNorSound`) but not this one: deleting it passed the
    /// full bundle (mutation R4-wake, executed round 9), and a focus that ran out while the lid was
    /// closed then never reached the history AC-04 autocompletes from.
    @Test("a manually titled focus that completes while the Mac sleeps is recorded into recent-task history at wake (AC-04/AC-08, review round 9 R9-F3)")
    func wakeCompletedManualFocusRecordsItsTaskName() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        controller.applyCommittedSettings(
            AppSettings(
                focusDuration: .seconds(1), shortBreakDuration: .seconds(1), longBreakDuration: .seconds(1),
                focusesBeforeLongBreak: 4, overtimeEnabled: false, autoStartEnabled: false
            ),
            isLaunchSeed: true
        )
        let store = SpySessionStoring()
        let enrichmentStore = SpySessionEnrichmentStoring()
        let coordinator = SessionPersistenceCoordinator(store: store, enrichmentStore: enrichmentStore)
        coordinator.attach(to: controller)
        await coordinator.restore() // fresh install: sets hasCompletedRestore, required by realignAfterWake

        controller.start(focusDuration: .seconds(1), title: "write the report")
        await coordinator.drainPendingOperations()
        // The lid closes mid-focus — the disk holds exactly that state — and reopens after the focus
        // has run out, so wake's reconcile (not a `tick()`) is what completes it.
        await store.setStubbedSnapshot(controller.snapshot())
        clock.advance(by: .seconds(1))
        await coordinator.realignAfterWake()

        try #require(await store.recordedSessions.count == 1, "sanity: wake's reconcile completed and recorded the focus")
        #expect(
            await enrichmentStore.recordedNames == ["write the report"],
            "a manually titled focus completed by wake's reconcile must reach recent-task history (AC-04) — the live write path never sees it, since the transition happens inside a controlled reconcile"
        )
    }

    @Test("a snapshot captured later than now (clock moved backward) preserves the session rather than resetting it (AC-09b)")
    func backwardClockPreservesSession() async throws {
        let clock = TestClock(now: Date(timeIntervalSince1970: 1_700_000_000))
        let controller = SessionController(clock: clock)
        let store = SpySessionStoring()
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)
        // A completed launch restore against a fresh install — sets `hasCompletedRestore`, the
        // precondition `realignAfterWake` now requires (F128).
        await coordinator.restore()

        // capturedAt is LATER than the clock's now — the system clock moved backward.
        await store.setStubbedSnapshot(makeSnapshot(
            state: .focus(remaining: .seconds(900)),
            capturedAt: Date(timeIntervalSince1970: 1_700_000_100)
        ))

        await coordinator.realignAfterWake()

        if case .focus(let remaining) = controller.state {
            #expect(remaining.asTestSeconds == 900, "elapsed must clamp to zero, not go negative or reset")
        } else {
            Issue.record("expected the session preserved as .focus, got \(controller.state)")
        }
    }

    @Test("AppLifecycleObserver calls realignAfterWake on a wake notification")
    func observerCallsCoordinatorOnWake() async throws {
        let clock = TestClock(now: Date(timeIntervalSince1970: 1_700_001_000))
        let controller = SessionController(clock: clock)
        let store = SpySessionStoring()
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)
        // A completed launch restore against a fresh install — sets `hasCompletedRestore`, the
        // precondition `realignAfterWake` now requires (F128).
        await coordinator.restore()

        await store.setStubbedSnapshot(makeSnapshot(
            state: .focus(remaining: .seconds(1500)),
            capturedAt: Date(timeIntervalSince1970: 1_700_000_500)
        ))
        // A private center: NSWorkspace.shared.notificationCenter is process-global, and this
        // suite's post would otherwise be visible to any other suite's live observer too (review
        // 2026-08-05 round 4, F51).
        let notificationCenter = NotificationCenter()
        let observer = AppLifecycleObserver(coordinator: coordinator, notificationCenter: notificationCenter)

        notificationCenter.post(name: NSWorkspace.didWakeNotification, object: nil)
        try await Task.sleep(for: .milliseconds(50))

        if case .focus(let remaining) = controller.state {
            #expect(remaining.asTestSeconds == 1000)
        } else {
            Issue.record("expected the observer to have triggered realignment, got \(controller.state)")
        }
        // `_ = observer` was not a lifetime guarantee: NotificationCenter retains only the
        // closure, which captures `observer` weakly, so ARC releasing `observer` at its last
        // syntactic use (the `init` call) could unregister it — via `deinit` — before the post
        // above ever lands (review 2026-08-05 round 4, F52).
        withExtendedLifetime(observer) {}
    }
}

@MainActor
@Suite("SessionPersistenceCoordinator — settings write path (T6, AC-10 settings variant)")
struct SessionPersistenceCoordinatorSettingsWriteTests {

    private func makeAppSettings() -> AppSettings {
        AppSettings(
            focusDuration: .seconds(3000), shortBreakDuration: .seconds(600),
            longBreakDuration: .seconds(1800), focusesBeforeLongBreak: 3,
            overtimeEnabled: true, autoStartEnabled: false
        )
    }

    @Test("a settings write failure is counted on its own counter, independent of the session counter")
    func settingsFailureCounterIsIndependent() async throws {
        let store = SpySessionStoring()
        let settingsStore = SpySettingsStoring()
        await settingsStore.setShouldThrowOnWrite(true)
        let coordinator = SessionPersistenceCoordinator(store: store, settingsStore: settingsStore)

        await coordinator.commitSettings(makeAppSettings())

        #expect(coordinator.consecutiveSettingsWriteFailures == 1)
        #expect(coordinator.consecutiveFailures == 0, "the session counter must not move")
    }

    @Test("a session write failure never moves the settings counter, and vice versa")
    func countersNeverCrossPollinate() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        let store = SpySessionStoring()
        await store.setShouldThrowOnWrite(true)
        let settingsStore = SpySettingsStoring()
        let coordinator = SessionPersistenceCoordinator(store: store, settingsStore: settingsStore)
        coordinator.attach(to: controller)

        controller.start(focusDuration: .seconds(1500), title: nil) // a failed session write
        try await Task.sleep(for: .milliseconds(20))
        #expect(coordinator.consecutiveFailures == 1)
        #expect(coordinator.consecutiveSettingsWriteFailures == 0, "a session failure must not move the settings counter")

        await settingsStore.setShouldThrowOnWrite(true)
        await coordinator.commitSettings(makeAppSettings()) // a failed settings write
        #expect(coordinator.consecutiveSettingsWriteFailures == 1)
        #expect(coordinator.consecutiveFailures == 1, "a settings failure must not reset or move the session counter")
    }

    @Test("a settings write failure tells the Engineer, in text distinguishable from a session-unprotected warning")
    func settingsFailureNoticeIsDistinct() async throws {
        let store = SpySessionStoring()
        let settingsStore = SpySettingsStoring()
        await settingsStore.setShouldThrowOnWrite(true)
        let coordinator = SessionPersistenceCoordinator(store: store, settingsStore: settingsStore)

        await coordinator.commitSettings(makeAppSettings())

        await coordinator.refreshPendingNotice()
        #expect(coordinator.pendingNotice == .settingsWriteFailure)
        #expect(NoticeBannerView.text(for: .settingsWriteFailure) != NoticeBannerView.text(for: .writeFailure))
    }

    @Test("a successful settings write resets the settings counter AND clears the pending notice (review round 10, R10 minors — C2 strengthens the notice half, previously untested)")
    func successResetsSettingsCounter() async throws {
        let store = SpySessionStoring()
        let settingsStore = SpySettingsStoring()
        await settingsStore.setShouldThrowOnWrite(true)
        let coordinator = SessionPersistenceCoordinator(store: store, settingsStore: settingsStore)

        await coordinator.commitSettings(makeAppSettings())
        #expect(coordinator.consecutiveSettingsWriteFailures == 1)
        await coordinator.refreshPendingNotice()
        #expect(coordinator.pendingSettingsNotice == .settingsWriteFailure, "sanity: the failure notice is showing before recovery")

        await settingsStore.setShouldThrowOnWrite(false)
        await coordinator.commitSettings(makeAppSettings())
        #expect(coordinator.consecutiveSettingsWriteFailures == 0)
        #expect(
            coordinator.pendingSettingsNotice == nil,
            "a since-recovered write must clear the notice too, without an intervening manual refreshPendingNotice() call — commitSettings's own success branch is what's under test here, not the refresh mechanism"
        )
    }

    @Test("a settings write that succeeds against a non-durable (in-memory-fallback) store still warns the Engineer, even after the launch notice was dismissed (review 2026-08-22, F14)")
    func settingsWriteIntoNonDurableStoreReassertsWarningAfterDismissal() async throws {
        let store = SpySessionStoring()
        let settingsStore = SpySettingsStoring()
        let coordinator = SessionPersistenceCoordinator(store: store, settingsStore: settingsStore)
        coordinator.markStoreNotDurable()
        #expect(coordinator.pendingNotice == .historyUnavailable)

        // The Engineer dismisses the launch-time warning — a plausible action, since it looks
        // like a one-time notice about history rather than an ongoing rhythm-loss risk.
        await coordinator.dismissNotice()
        #expect(coordinator.pendingNotice == nil)

        // A settings write against the same undurable store "succeeds" (the in-memory container
        // accepts everything) — but the rhythm just saved is exactly as doomed as before dismissal.
        await coordinator.commitSettings(makeAppSettings())

        #expect(
            coordinator.pendingNotice == .settingsWriteFailure,
            "a write into a non-durable store must re-warn about the RHYTHM specifically, not reuse .historyUnavailable's copy — that message names the history store's own open failure, a different cause, and reusing it here re-commits the exact misattribution AC-10 exists to prevent (review round 2, G4)"
        )
        #expect(
            NoticeBannerView.text(for: try #require(coordinator.pendingNotice)) == "Your rhythm couldn't be saved.",
            "the surfaced copy itself must say the RHYTHM wasn't saved, not that history is unavailable"
        )
    }

    @Test("a settings write failure surfaces even while the launch history notice is still undismissed (review round 3, H6)")
    func settingsFailureSurfacesWithoutDismissingHistoryNoticeFirst() async throws {
        let store = SpySessionStoring()
        let settingsStore = SpySettingsStoring()
        let coordinator = SessionPersistenceCoordinator(store: store, settingsStore: settingsStore)
        coordinator.markStoreNotDurable()
        #expect(coordinator.pendingNotice == .historyUnavailable, "the launch-time history notice is pending, undismissed")

        // The ordinary path: the Engineer never dismisses the history banner before editing
        // settings. G4's own regression test only proved this by dismissing it first — the
        // un-dismissed path, the common one, previously still showed `.historyUnavailable`.
        await coordinator.commitSettings(makeAppSettings())

        #expect(
            coordinator.pendingNotice == .settingsWriteFailure,
            "the settings failure must surface on its own — it must not be masked by an unrelated, already-pending history notice"
        )
        let fired = await coordinator.allPendingNotices
        #expect(fired.contains(.historyUnavailable), "the history notice is still genuinely pending underneath, just not the one shown")
    }

    @Test("a settings write failure surfaces via pendingSettingsNotice even when a higher-ranked SESSION notice already occupies the global pendingNotice slot (review round 5, NEW-1b)")
    func settingsFailureSurfacesViaSettingsScopedNoticeUnderAHigherRankedSessionNotice() async throws {
        let store = SpySessionStoring()
        await store.setShouldThrowOnWrite(true)
        let settingsStore = SpySettingsStoring()
        await settingsStore.setShouldThrowOnWrite(true)
        let coordinator = SessionPersistenceCoordinator(store: store, settingsStore: settingsStore)
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        coordinator.attach(to: controller)

        // Two consecutive session-write failures queue `.writeFailure` — it outranks
        // `.settingsWriteFailure` in the GLOBAL priority order.
        controller.start(focusDuration: .seconds(1500), title: nil)
        try await Task.sleep(for: .milliseconds(30))
        controller.pause()
        try await Task.sleep(for: .milliseconds(30))
        await coordinator.refreshPendingNotice()
        #expect(coordinator.pendingNotice == .writeFailure, "the session notice must already be the globally-ranked one")

        // A settings write now fails too. The global `pendingNotice` correctly keeps showing the
        // higher-ranked session notice (that ranking is correct for the popover) — but the settings
        // window must still be told its own failure via the settings-scoped field, not silently
        // show nothing.
        let succeeded = await coordinator.commitSettings(makeAppSettings())
        #expect(succeeded == false)

        #expect(coordinator.pendingNotice == .writeFailure, "the global ranking is unaffected — a session notice still legitimately outranks a settings one for the popover")
        #expect(
            coordinator.pendingSettingsNotice == .settingsWriteFailure,
            "the settings-scoped notice must surface the settings failure regardless of what outranks it globally"
        )
        withExtendedLifetime(controller) {}
    }

    @Test("dismissing the settings-scoped notice by value clears it even when it is not the globally-ranked pendingNotice (review round 5, NEW-1b)")
    func dismissingSettingsScopedNoticeByValueClearsIt() async throws {
        let store = SpySessionStoring()
        await store.setShouldThrowOnWrite(true)
        let settingsStore = SpySettingsStoring()
        await settingsStore.setShouldThrowOnWrite(true)
        let coordinator = SessionPersistenceCoordinator(store: store, settingsStore: settingsStore)
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        coordinator.attach(to: controller)

        controller.start(focusDuration: .seconds(1500), title: nil)
        try await Task.sleep(for: .milliseconds(30))
        controller.pause()
        try await Task.sleep(for: .milliseconds(30))
        await coordinator.commitSettings(makeAppSettings())
        #expect(coordinator.pendingSettingsNotice == .settingsWriteFailure)

        await coordinator.dismissNotice(.settingsWriteFailure)

        #expect(coordinator.pendingSettingsNotice == nil, "dismissing the settings notice by value must clear it")
        #expect(coordinator.pendingNotice == .writeFailure, "the unrelated, higher-ranked session notice must be untouched by dismissing the settings one")
        withExtendedLifetime(controller) {}
    }

    @Test("a write into a non-durable store counts as a settings-write failure, not a silent zero (review round 3, H14)")
    func nonDurableWriteCountsAsFailure() async throws {
        let store = SpySessionStoring()
        let settingsStore = SpySettingsStoring()
        let coordinator = SessionPersistenceCoordinator(store: store, settingsStore: settingsStore)
        coordinator.markStoreNotDurable()

        await coordinator.commitSettings(makeAppSettings())

        #expect(
            coordinator.consecutiveSettingsWriteFailures == 1,
            "a write the Engineer is told failed must not simultaneously report zero consecutive failures"
        )
    }

    @Test("a settings commit that times out counts as a failure and surfaces AC-10's notice, exactly as a fast rejection would (review round 8, R8-1)")
    func timedOutCommitCountsAsFailureAndSurfacesNotice() async throws {
        let store = SpySessionStoring()
        let settingsStore = SpySettingsStoring()
        let coordinator = SessionPersistenceCoordinator(store: store, settingsStore: settingsStore)

        // No store call is involved on the timeout path — the write itself is still racing in the
        // background (`SettingsWindowController.commitOrTimeout`'s doc) — so this is called
        // directly, the same way the timeout branch calls it.
        coordinator.noteSettingsCommitTimedOut()

        #expect(coordinator.consecutiveSettingsWriteFailures == 1)
        await coordinator.refreshPendingNotice()
        #expect(
            coordinator.pendingSettingsNotice == .settingsWriteFailure,
            "a timeout must surface the same AC-10 notice a fast rejection would — silence here is exactly what R8-1 found: the Engineer sees nothing at all"
        )
    }

    @Test("a genuine write failure that ALSO raced past the timeout counts twice — a known, accepted double-count, not silently reconciled (review round 11, R11-2 reverts round 10's R10-3 attempt: the reconciliation flag had no attempt identity, so it also silently swallowed an UNRELATED later attempt's genuine failure whenever an earlier write timed out and never resolved — a worse defect than the double-count it fixed, on a counter with no production reader today — see noteSettingsCommitTimedOut's doc)")
    func timedOutThenGenuinelyFailingWriteCountsTwiceByDesign() async throws {
        let store = SpySessionStoring()
        let settingsStore = SpySettingsStoring()
        await settingsStore.setShouldThrowOnWrite(true)
        let coordinator = SessionPersistenceCoordinator(store: store, settingsStore: settingsStore)

        // Models `commitOrTimeout`'s exact ordering when the write is slow enough that the timeout
        // wins the race first, and the real (still-running-in-the-background) write is the one
        // that ultimately fails: `noteSettingsCommitTimedOut()` fires first (the timeout side),
        // then the real `commitSettings` call resolves afterward with the write's genuine outcome.
        // The identical sequence also models the case R11-2 specifically found broken in round
        // 10's reverted fix: a permanently-hung write (attempt A) followed by a wholly separate,
        // later close attempt (attempt B) whose own write genuinely fails — with no attempt
        // identity anywhere in this API, both scenarios are the same two calls, and BOTH failures
        // must count.
        coordinator.noteSettingsCommitTimedOut()
        #expect(coordinator.consecutiveSettingsWriteFailures == 1, "sanity: the timeout itself counts once")

        let succeeded = await coordinator.commitSettings(makeAppSettings())

        #expect(!succeeded)
        #expect(
            coordinator.consecutiveSettingsWriteFailures == 2,
            "the counter has no production reader today, so a rare double-count on one race is accepted rather than chased with more reconciliation state that risks silently swallowing a genuinely separate failure instead"
        )
    }

    @Test("a write that times out and then genuinely SUCCEEDS still self-heals to zero (unaffected by R11-2's revert — the success branch's reset was never gated on the removed flag)")
    func timedOutThenGenuinelySucceedingWriteSelfHeals() async throws {
        let store = SpySessionStoring()
        let settingsStore = SpySettingsStoring()
        let coordinator = SessionPersistenceCoordinator(store: store, settingsStore: settingsStore)

        coordinator.noteSettingsCommitTimedOut()
        #expect(coordinator.consecutiveSettingsWriteFailures == 1)

        let succeeded = await coordinator.commitSettings(makeAppSettings())

        #expect(succeeded)
        #expect(coordinator.consecutiveSettingsWriteFailures == 0, "a write that eventually lands durably must clear the provisional timeout failure")
    }
}

@MainActor
@Suite("SessionPersistenceCoordinator — settings launch-restore (T7, AC-02/AC-04b)")
struct SessionPersistenceCoordinatorSettingsRestoreTests {

    private func makeAppSettings(
        focusDuration: Duration = .seconds(1500),
        shortBreakDuration: Duration = .seconds(300),
        longBreakDuration: Duration = .seconds(900),
        focusesBeforeLongBreak: Int = 4,
        overtimeEnabled: Bool = false,
        autoStartEnabled: Bool = true
    ) -> AppSettings {
        AppSettings(
            focusDuration: focusDuration, shortBreakDuration: shortBreakDuration,
            longBreakDuration: longBreakDuration, focusesBeforeLongBreak: focusesBeforeLongBreak,
            overtimeEnabled: overtimeEnabled, autoStartEnabled: autoStartEnabled
        )
    }

    @Test("a clean stored rhythm loads and is offered unchanged at launch (AC-02)")
    func cleanRhythmLoadsUnchanged() async throws {
        let settingsStore = SettingsStore(container: try makeTestContainer())
        let clean = makeAppSettings()
        try await settingsStore.saveSettings(clean)
        let coordinator = SessionPersistenceCoordinator(store: SpySessionStoring(), settingsStore: settingsStore)

        let loaded = await coordinator.loadSettingsAtLaunch()

        #expect(loaded == clean)
        #expect(coordinator.pendingNotice == nil)
    }

    @Test("no row present (fresh install) offers Deep Work with no notice")
    func freshInstallOffersDeepWorkWithNoNotice() async throws {
        let settingsStore = SettingsStore(container: try makeTestContainer())
        let coordinator = SessionPersistenceCoordinator(store: SpySessionStoring(), settingsStore: settingsStore)

        let loaded = await coordinator.loadSettingsAtLaunch()

        #expect(loaded.focusDuration == RhythmPreset.deepWork.focusDuration)
        #expect(loaded.shortBreakDuration == RhythmPreset.deepWork.shortBreakDuration)
        #expect(loaded.longBreakDuration == RhythmPreset.deepWork.longBreakDuration)
        #expect(loaded.focusesBeforeLongBreak == RhythmPreset.deepWork.focusesBeforeLongBreak)
        // The two toggles aren't pinned via RhythmPreset (presets don't carry them) — asserted
        // directly against the fallback's own documented values (review round 10, R10 minors —
        // C3: previously unpinned, only the four numbers were).
        #expect(loaded.overtimeEnabled == true)
        #expect(loaded.autoStartEnabled == false)
        #expect(coordinator.pendingNotice == nil)
    }

    @Test("a corrupted focus duration falls back to Deep Work's number for that field alone, with a distinct notice (AC-04b)")
    func corruptedFieldFallsBackWithDistinctNotice() async throws {
        let container = try makeTestContainer()
        let context = ModelContext(container)
        context.insert(StoredSettings(
            focusSeconds: -1, // corrupted
            shortBreakSeconds: 300, longBreakSeconds: 900,
            focusesBeforeLongBreak: 4, overtimeEnabled: false, autoStartEnabled: true
        ))
        try context.save()
        let settingsStore = SettingsStore(container: container)
        let coordinator = SessionPersistenceCoordinator(store: SpySessionStoring(), settingsStore: settingsStore)

        let loaded = await coordinator.loadSettingsAtLaunch()

        #expect(loaded.focusDuration == RhythmPreset.deepWork.focusDuration, "the corrupted field falls back to Deep Work's number")
        #expect(loaded.shortBreakDuration == .seconds(300), "an untouched valid field is never overwritten")
        #expect(loaded.focusesBeforeLongBreak == 4)
        #expect(loaded.overtimeEnabled == false)
        #expect(loaded.autoStartEnabled == true)

        await coordinator.refreshPendingNotice()
        #expect(coordinator.pendingNotice == .corruptedSettings)
        #expect(NoticeBannerView.text(for: .corruptedSettings) != NoticeBannerView.text(for: .unrestorableState))
    }

    @Test("a corrupted threshold below one falls back independently of the duration fields (AC-04b)")
    func corruptedThresholdFallsBackIndependently() async throws {
        let container = try makeTestContainer()
        let context = ModelContext(container)
        context.insert(StoredSettings(
            focusSeconds: 1500, shortBreakSeconds: 300, longBreakSeconds: 900,
            focusesBeforeLongBreak: 0, // corrupted
            overtimeEnabled: false, autoStartEnabled: true
        ))
        try context.save()
        let settingsStore = SettingsStore(container: container)
        let coordinator = SessionPersistenceCoordinator(store: SpySessionStoring(), settingsStore: settingsStore)

        let loaded = await coordinator.loadSettingsAtLaunch()

        #expect(loaded.focusesBeforeLongBreak == RhythmPreset.deepWork.focusesBeforeLongBreak)
        #expect(loaded.focusDuration == .seconds(1500), "the valid duration fields are untouched")
    }

    @Test("a settings read that THROWS against an open store falls back to Deep Work with a notice — distinct from the silent fresh-install path (review 2026-08-22, F4)")
    func throwingReadFallsBackWithNotice() async throws {
        let settingsStore = SpySettingsStoring()
        await settingsStore.setShouldThrowOnRead(true)
        let coordinator = SessionPersistenceCoordinator(store: SpySessionStoring(), settingsStore: settingsStore)

        let loaded = await coordinator.loadSettingsAtLaunch()

        #expect(loaded.focusDuration == RhythmPreset.deepWork.focusDuration)
        #expect(
            coordinator.pendingNotice == .settingsUnreadable,
            "a throw against an open store is a real fault and must not be silently presented as a working, empty app — and, since NOTHING was read, must not reuse .corruptedSettings' \"part of\" wording (review round 3, H4)"
        )
    }

    @Test("a nil read against a degraded (undurable) store is a real fault, not a fresh install, and must not be silently presented as one (review round 7, R7-2)")
    func degradedStoreNilReadFallsBackWithNotice() async throws {
        // No row was ever written and none ever could be — the store fell back to an in-memory
        // container at composition time (`markStoreNotDurable()`), so `loadSettings()` returns
        // `nil` with no throw, indistinguishable at the store level from a genuine fresh install.
        let settingsStore = SettingsStore(container: try makeTestContainer())
        let coordinator = SessionPersistenceCoordinator(store: SpySessionStoring(), settingsStore: settingsStore)
        coordinator.markStoreNotDurable()

        let loaded = await coordinator.loadSettingsAtLaunch()

        #expect(loaded.focusDuration == RhythmPreset.deepWork.focusDuration, "still falls back to Deep Work's numbers")
        #expect(loaded.overtimeEnabled == true, "the toggle defaults fall back too, not only the four numbers (review round 10, R10 minors — C3)")
        #expect(loaded.autoStartEnabled == false)
        #expect(
            coordinator.pendingNotice == .historyUnavailable,
            "sanity: the higher-ranked history notice `markStoreNotDurable()` already queued must still win the popover's single slot"
        )
        #expect(
            coordinator.pendingSettingsNotice == .settingsUnreadable,
            "the settings window's own seam must surface that the Engineer's rhythm was silently replaced with Deep Work's defaults — not conflated with the silent fresh-install path a healthy store takes, and not hidden behind the higher-ranked history notice"
        )
    }

    @Test("the per-field fallback and the total-read-failure fallback fire genuinely distinct notices, with distinct copy (review round 3, H4)")
    func perFieldAndTotalFailureNoticesAreDistinct() async throws {
        let container = try makeTestContainer()
        let context = ModelContext(container)
        context.insert(StoredSettings(
            focusSeconds: -1, // corrupted — the per-field branch
            shortBreakSeconds: 300, longBreakSeconds: 900,
            focusesBeforeLongBreak: 4, overtimeEnabled: false, autoStartEnabled: true
        ))
        try context.save()
        let partialCoordinator = SessionPersistenceCoordinator(
            store: SpySessionStoring(), settingsStore: SettingsStore(container: container)
        )
        _ = await partialCoordinator.loadSettingsAtLaunch()
        await partialCoordinator.refreshPendingNotice()
        #expect(partialCoordinator.pendingNotice == .corruptedSettings)

        let unreadableSettingsStore = SpySettingsStoring()
        await unreadableSettingsStore.setShouldThrowOnRead(true)
        let totalFailureCoordinator = SessionPersistenceCoordinator(store: SpySessionStoring(), settingsStore: unreadableSettingsStore)
        _ = await totalFailureCoordinator.loadSettingsAtLaunch()
        #expect(totalFailureCoordinator.pendingNotice == .settingsUnreadable)

        #expect(
            NoticeBannerView.text(for: .corruptedSettings) != NoticeBannerView.text(for: .settingsUnreadable),
            "a partial fallback and a total read failure are different truths and must never share copy"
        )
        #expect(NoticeBannerView.text(for: .corruptedSettings).localizedCaseInsensitiveContains("part of"))
    }
}

@MainActor
@Suite("SessionPersistenceCoordinator — zero settings writes per tick (T15, spec §6)")
struct SessionPersistenceCoordinatorZeroSettingsWritesTests {

    @Test("a tick-driven countdown, with no settings commit, writes to the settings store zero times")
    func tickDrivenCountdownWritesNoSettings() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        let store = SpySessionStoring()
        let settingsStore = SpySettingsStoring()
        let coordinator = SessionPersistenceCoordinator(store: store, settingsStore: settingsStore)
        coordinator.attach(to: controller)

        controller.start(focusDuration: .seconds(1500), title: nil)
        try await Task.sleep(for: .milliseconds(20))

        for _ in 0..<50 {
            clock.advance(by: .seconds(1))
            controller.tick()
        }
        try await Task.sleep(for: .milliseconds(20))

        #expect(await settingsStore.savedSettings.isEmpty, "no settings commit happened — a tick must never write to the settings store")
    }
}

/// T15 — fault-injection completeness: each of the four settings-presets failure modes fires
/// exactly its own distinct notice, never another class's (spec AC-10/AC-11/AC-04b).
@MainActor
@Suite("Fault injection — one notice class per fault (T15)")
struct SettingsPresetsFaultInjectionTests {

    private func assertOnly(_ expected: PendingNotice, firesOn coordinator: SessionPersistenceCoordinator) async {
        #expect(coordinator.pendingNotice == expected)
        // The real underlying SET, not just the single value `pendingNotice` surfaces by priority
        // (review 2026-08-22, F8) — checking `pendingNotice != other` for every other class is
        // tautological once `pendingNotice == expected` already holds, since it is one nullable
        // field; this instead proves no OTHER class quietly fired alongside the one that won.
        let fired = await coordinator.allPendingNotices
        #expect(fired == [expected], "exactly \(expected) must be pending — got \(fired)")
    }

    @Test("a forced settings-write failure fires .settingsWriteFailure alone")
    func forcedSettingsWriteFailure() async throws {
        let settingsStore = SpySettingsStoring()
        await settingsStore.setShouldThrowOnWrite(true)
        let coordinator = SessionPersistenceCoordinator(store: SpySessionStoring(), settingsStore: settingsStore)

        await coordinator.commitSettings(AppSettings(
            focusDuration: .seconds(1500), shortBreakDuration: .seconds(300),
            longBreakDuration: .seconds(900), focusesBeforeLongBreak: 4,
            overtimeEnabled: true, autoStartEnabled: false
        ))
        await coordinator.refreshPendingNotice()

        await assertOnly(.settingsWriteFailure, firesOn: coordinator)
    }

    @Test("a forced container-open failure fires .historyUnavailable alone")
    func forcedContainerOpenFailure() async throws {
        let container = try makeTestContainer()
        let controller = SessionController(clock: TestClock())
        let coordinator = AppComposition.makePersistence(
            controller: controller, store: SessionStore(container: container), settingsStore: nil, enrichmentStore: NoOpSessionEnrichmentStoring(), worklogStore: UnavailableWorklogStore(), localDataResetter: UnavailableLocalDataResetter(), clock: SystemClock(), storeIsDurable: false
        )
        await coordinator.refreshPendingNotice()

        await assertOnly(.historyUnavailable, firesOn: coordinator)
        withExtendedLifetime(controller) {}
    }

    @Test("a forced upgrade-timeout (an on-disk store the real migration plan cannot open) fires .historyUnavailable alone")
    func forcedUpgradeTimeout() async throws {
        // A migration that "cannot complete" and a container that "cannot open" share the exact
        // same fallback path in production (`makeStoreContainer`'s in-memory branch), so a garbage
        // on-disk file exercises the failure this fault class describes. The other way into that
        // branch — an open still running at `storeOpenTimeout`, which had no bound at all when this
        // test was written — is `StoreOpenTimeoutTests`.
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("focusbar-corrupt-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) } // review round 11, R11-9
        let url = dir.appendingPathComponent("store.sqlite")
        try Data("not a valid sqlite file".utf8).write(to: url)

        let resolved = try AppComposition.makeStoreContainer(url: url)
        #expect(!resolved.isDurable, "a garbage file must fail to open and fall back to in-memory")

        let controller = SessionController(clock: TestClock())
        let coordinator = AppComposition.makePersistence(
            controller: controller, store: SessionStore(container: resolved.container), settingsStore: nil, enrichmentStore: NoOpSessionEnrichmentStoring(), worklogStore: UnavailableWorklogStore(), localDataResetter: UnavailableLocalDataResetter(), clock: SystemClock(), storeIsDurable: resolved.isDurable
        )
        await coordinator.refreshPendingNotice()

        await assertOnly(.historyUnavailable, firesOn: coordinator)
        withExtendedLifetime(controller) {}
    }

    @Test("a seeded corrupt settings value fires .corruptedSettings alone (AC-04b)")
    func seededCorruptValue() async throws {
        let container = try makeTestContainer()
        let context = ModelContext(container)
        context.insert(StoredSettings(
            focusSeconds: -1, shortBreakSeconds: 300, longBreakSeconds: 900,
            focusesBeforeLongBreak: 4, overtimeEnabled: true, autoStartEnabled: false
        ))
        try context.save()
        let coordinator = SessionPersistenceCoordinator(
            store: SpySessionStoring(), settingsStore: SettingsStore(container: container)
        )

        _ = await coordinator.loadSettingsAtLaunch()
        await coordinator.refreshPendingNotice()

        await assertOnly(.corruptedSettings, firesOn: coordinator)
    }
}
