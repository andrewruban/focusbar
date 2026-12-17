import Testing
import Foundation
import FocusCore
@testable import FocusBar

/// A `SessionStoring` whose launch read parks until the test opens it, and whose completed-focus
/// write can be made to fail. It exists for one case: `restore()`'s PREVIEW branch is only reached
/// when the Engineer acts while the launch read is in flight, so the read has to be held open.
/// (`DelayedSessionStoring` holds a read open too, but cannot fail a record write.)
private actor GatedLoadSessionStoring: SessionStoring {
    struct Failure: Error {}

    var stubbedSnapshot: Snapshot?
    var failsRecordWrites = false
    private(set) var loadHasBegun = false
    private(set) var recordedSessions: [FocusSession] = []
    private var isOpen = false
    private var parkedRead: CheckedContinuation<Void, Never>?

    func setStubbedSnapshot(_ snapshot: Snapshot?) { stubbedSnapshot = snapshot }
    func setFailsRecordWrites(_ value: Bool) { failsRecordWrites = value }

    func openTheRead() {
        isOpen = true
        parkedRead?.resume()
        parkedRead = nil
    }

    func loadLiveSnapshot() async throws -> Snapshot? {
        loadHasBegun = true
        if !isOpen { await withCheckedContinuation { parkedRead = $0 } }
        return stubbedSnapshot
    }

    func saveLiveSnapshot(_ snapshot: Snapshot, markingPending notice: PendingNotice?) async throws {}

    func recordCompletedFocus(
        _ session: FocusSession, advancingTo snapshot: Snapshot, markingPending notice: PendingNotice?
    ) async throws {
        if failsRecordWrites { throw Failure() }
        recordedSessions.append(session)
    }

    func loadHistory() async throws -> HistoryLoadResult { HistoryLoadResult(sessions: [], hadDamagedRecords: false) }
    func setNoticePending(_ notice: PendingNotice, _ isPending: Bool) async throws {}
    func pendingNotices() async throws -> Set<PendingNotice> { [] }
    func updateSessionTitle(_ title: String, for sessionID: UUID) async throws {}
}

/// today-worklog ADR-0003: a completed focus that `reconcile` emits on RESTORE or WAKE advances
/// `storeRevision` (landed) or raises `.unsavedCompletion` and advances it (failed), exactly as the
/// live transition path does; a restore or wake that emits no session does neither. The live path
/// is pinned in `SessionPersistenceStoreRevisionTests`; `storeRevision`'s doc comment used to say
/// these paths were not pinned.
///
/// A snapshot "emits a completion" here when it holds a focus with 1500 s remaining, overtime off,
/// and the clock has moved 1600 s past its `capturedAt`.
@MainActor
@Suite("Worklog revision and incompleteness on restore and wake reconcile (ADR-0003)", .timeLimit(.minutes(1)))
struct SessionPersistenceWorklogReconcileTests {

    private static let completingElapsed = Duration.seconds(1600)
    private static let notExpiredElapsed = Duration.seconds(60)

    private func focusSnapshot(at instant: Date) -> Snapshot {
        makeSnapshot(state: .focus(remaining: .seconds(1500)), capturedAt: instant, overtimeEnabled: false)
    }

    /// What the Today view would be told about a one-hour window around the coordinator's clock.
    private func incompleteness(_ rig: WorklogCoordinatorRig) async -> Set<WorklogIncompleteness>? {
        let now = rig.clock.now
        return await rig.coordinator
            .readWorklogDay(from: now.addingTimeInterval(-3600), before: now.addingTimeInterval(3600))
            .incompleteness
    }

    // MARK: Wake

    @Test("wake: a reconciled completion whose record landed advances storeRevision by exactly one")
    func wakeCompletionLandedAdvancesByOne() async {
        let rig = WorklogCoordinatorRig()
        await rig.coordinator.restore()
        await rig.sessionStore.setStubbedSnapshot(focusSnapshot(at: rig.clock.now))
        rig.clock.advance(by: Self.completingElapsed)
        let before = rig.coordinator.storeRevision

        await rig.coordinator.realignAfterWake()

        #expect(await rig.sessionStore.recordedSessions.count == 1, "sanity: the wake recorded the completed focus")
        #expect(rig.coordinator.storeRevision == before + 1)
        #expect(await incompleteness(rig) == [], "a record that landed leaves the day complete")
    }

    @Test("wake: a reconciled completion whose record FAILED advances storeRevision by exactly one and reports an unsaved completion")
    func wakeCompletionFailedAdvancesByOneAndIsUnsaved() async {
        let rig = WorklogCoordinatorRig()
        await rig.coordinator.restore()
        await rig.sessionStore.setStubbedSnapshot(focusSnapshot(at: rig.clock.now))
        await rig.sessionStore.setShouldThrowOnWrite(true)
        rig.clock.advance(by: Self.completingElapsed)
        let before = rig.coordinator.storeRevision

        await rig.coordinator.realignAfterWake()

        #expect(rig.coordinator.consecutiveFailures == 1, "sanity: the record write failed")
        #expect(await rig.sessionStore.recordedSessions.isEmpty, "sanity: nothing was recorded")
        #expect(rig.coordinator.storeRevision == before + 1)
        #expect(await incompleteness(rig) == [.unsavedCompletion])
    }

    @Test("wake: a snapshot-only realignment does not advance storeRevision and raises no unsaved completion")
    func wakeSnapshotOnlyDoesNotAdvance() async {
        let rig = WorklogCoordinatorRig()
        await rig.coordinator.restore()
        await rig.sessionStore.setStubbedSnapshot(focusSnapshot(at: rig.clock.now))
        rig.clock.advance(by: Self.notExpiredElapsed)
        let before = rig.coordinator.storeRevision

        await rig.coordinator.realignAfterWake()

        #expect(await rig.sessionStore.savedSnapshots.count == 1, "sanity: the wake wrote a snapshot")
        #expect(await rig.sessionStore.recordedSessions.isEmpty, "sanity: it recorded no session")
        #expect(rig.coordinator.storeRevision == before)
        #expect(await incompleteness(rig) == [])
    }

    @Test("wake: a snapshot-only realignment whose write FAILS still does not advance storeRevision or raise an unsaved completion")
    func wakeSnapshotOnlyFailedWriteDoesNotAdvance() async {
        let rig = WorklogCoordinatorRig()
        await rig.coordinator.restore()
        await rig.sessionStore.setStubbedSnapshot(focusSnapshot(at: rig.clock.now))
        await rig.sessionStore.setShouldThrowOnWrite(true)
        rig.clock.advance(by: Self.notExpiredElapsed)
        let before = rig.coordinator.storeRevision

        await rig.coordinator.realignAfterWake()

        #expect(rig.coordinator.consecutiveFailures == 1, "sanity: the snapshot write failed")
        #expect(rig.coordinator.storeRevision == before)
        #expect(await incompleteness(rig) == [], "losing a snapshot loses no session")
    }

    @Test("wake: a snapshot load that throws raises no unsaved completion and does not advance storeRevision")
    func wakeLoadFailureRaisesNothing() async {
        let rig = WorklogCoordinatorRig()
        await rig.coordinator.restore()
        // A row that WOULD complete a focus, so a regression that treated a failure before
        // `reconcile` as a lost session would have something to report.
        await rig.sessionStore.setStubbedSnapshot(focusSnapshot(at: rig.clock.now))
        await rig.sessionStore.setStubbedLoadError(SpySessionStoring.UnreadableSnapshot())
        rig.clock.advance(by: Self.completingElapsed)
        let before = rig.coordinator.storeRevision

        await rig.coordinator.realignAfterWake()

        #expect(rig.coordinator.consecutiveFailures == 0, "sanity: a failed read is not a write failure")
        #expect(rig.coordinator.storeRevision == before)
        #expect(await incompleteness(rig) == [])
    }

    // MARK: Restore, main path

    @Test("restore: a reconciled completion whose record landed advances storeRevision by exactly one")
    func restoreCompletionLandedAdvancesByOne() async {
        let rig = WorklogCoordinatorRig()
        await rig.sessionStore.setStubbedSnapshot(focusSnapshot(at: rig.clock.now))
        rig.clock.advance(by: Self.completingElapsed)
        let before = rig.coordinator.storeRevision

        await rig.coordinator.restore()

        #expect(await rig.sessionStore.recordedSessions.count == 1, "sanity: restore recorded the completed focus")
        #expect(rig.coordinator.storeRevision == before + 1)
        #expect(await incompleteness(rig) == [])
    }

    @Test("restore: a reconciled completion whose record FAILED advances storeRevision by exactly one and reports an unsaved completion")
    func restoreCompletionFailedAdvancesByOneAndIsUnsaved() async {
        let rig = WorklogCoordinatorRig()
        await rig.sessionStore.setStubbedSnapshot(focusSnapshot(at: rig.clock.now))
        await rig.sessionStore.setShouldThrowOnWrite(true)
        rig.clock.advance(by: Self.completingElapsed)
        let before = rig.coordinator.storeRevision

        await rig.coordinator.restore()

        #expect(rig.coordinator.consecutiveFailures == 1, "sanity: the record write failed")
        #expect(await rig.sessionStore.recordedSessions.isEmpty, "sanity: nothing was recorded")
        #expect(rig.coordinator.storeRevision == before + 1)
        #expect(await incompleteness(rig) == [.unsavedCompletion])
    }

    @Test("restore: a snapshot-only restore does not advance storeRevision and raises no unsaved completion")
    func restoreSnapshotOnlyDoesNotAdvance() async {
        let rig = WorklogCoordinatorRig()
        await rig.sessionStore.setStubbedSnapshot(focusSnapshot(at: rig.clock.now))
        rig.clock.advance(by: Self.notExpiredElapsed)
        let before = rig.coordinator.storeRevision

        await rig.coordinator.restore()

        #expect(await rig.sessionStore.savedSnapshots.count == 1, "sanity: restore wrote a snapshot")
        #expect(await rig.sessionStore.recordedSessions.isEmpty, "sanity: it recorded no session")
        #expect(rig.coordinator.storeRevision == before)
        #expect(await incompleteness(rig) == [])
    }

    @Test("restore: a snapshot-only restore whose write FAILS still does not advance storeRevision or raise an unsaved completion")
    func restoreSnapshotOnlyFailedWriteDoesNotAdvance() async {
        let rig = WorklogCoordinatorRig()
        await rig.sessionStore.setStubbedSnapshot(focusSnapshot(at: rig.clock.now))
        await rig.sessionStore.setShouldThrowOnWrite(true)
        rig.clock.advance(by: Self.notExpiredElapsed)
        let before = rig.coordinator.storeRevision

        await rig.coordinator.restore()

        #expect(rig.coordinator.consecutiveFailures == 1, "sanity: the snapshot write failed")
        #expect(rig.coordinator.storeRevision == before)
        #expect(await incompleteness(rig) == [], "losing a snapshot loses no session")
    }

    // MARK: Restore, preview branch (the Engineer acted while the launch read was in flight)

    /// Starts a restore against a held-open read whose row holds an expired focus, makes the
    /// Engineer start a focus inside that window (which is what routes `restore()` to its preview
    /// branch), then lets the read finish. The clock is advanced BEFORE the Engineer's start so the
    /// live focus is not itself expired — only the stored one is, so the single completion in play
    /// is the one the preview emits.
    private func restoreInterruptedByACommand(
        recordsFail: Bool
    ) async throws -> (coordinator: SessionPersistenceCoordinator, store: GatedLoadSessionStoring, clock: TestClock, controller: SessionController) {
        let clock = TestClock()
        let controller = SessionController(clock: clock, tickInterval: .seconds(3600))
        let store = GatedLoadSessionStoring()
        let coordinator = SessionPersistenceCoordinator(
            store: store, worklogStore: ScriptedWorklogStore(), clock: clock)
        coordinator.attach(to: controller)
        await store.setStubbedSnapshot(focusSnapshot(at: clock.now))
        await store.setFailsRecordWrites(recordsFail)
        clock.advance(by: Self.completingElapsed)

        let restoring = Task { @MainActor in await coordinator.restore() }
        let begun = await eventually { await store.loadHasBegun }
        try #require(begun, "the launch read under test never began")

        controller.start(focusDuration: .seconds(1500), title: nil)
        await store.openTheRead()
        await restoring.value
        await coordinator.drainPendingOperations()
        return (coordinator, store, clock, controller)
    }

    @Test("restore preview branch: a completion whose record landed advances storeRevision by exactly one")
    func restorePreviewCompletionLandedAdvancesByOne() async throws {
        let run = try await restoreInterruptedByACommand(recordsFail: false)

        #expect(await run.store.recordedSessions.count == 1, "sanity: the preview recorded the stored completion")
        #expect(run.coordinator.storeRevision == 1)
        let now = run.clock.now
        let outcome = await run.coordinator.readWorklogDay(
            from: now.addingTimeInterval(-3600), before: now.addingTimeInterval(3600))
        #expect(outcome.incompleteness == [])
        withExtendedLifetime(run.controller) {}
    }

    @Test("restore preview branch: a completion whose record FAILED advances storeRevision by exactly one and reports an unsaved completion")
    func restorePreviewCompletionFailedAdvancesByOneAndIsUnsaved() async throws {
        let run = try await restoreInterruptedByACommand(recordsFail: true)

        #expect(await run.store.recordedSessions.isEmpty, "sanity: nothing was recorded")
        #expect(run.coordinator.consecutiveFailures == 1, "sanity: the record write failed")
        #expect(run.coordinator.storeRevision == 1)
        let now = run.clock.now
        let outcome = await run.coordinator.readWorklogDay(
            from: now.addingTimeInterval(-3600), before: now.addingTimeInterval(3600))
        #expect(outcome.incompleteness == [.unsavedCompletion])
        withExtendedLifetime(run.controller) {}
    }
}
