import Testing
import Foundation
import SwiftData
import FocusCore
import FocusData
@testable import FocusBar

/// A store double that delays every write by a fixed amount, so a test can prove a caller truly
/// awaited it rather than firing-and-forgetting.
actor SlowSessionStoring: SessionStoring {
    private var snapshot: Snapshot?
    private(set) var writeCompleted = false
    let delay: Duration

    init(delay: Duration = .milliseconds(80)) { self.delay = delay }

    func loadLiveSnapshot() async throws -> Snapshot? { snapshot }
    func saveLiveSnapshot(_ snapshot: Snapshot, markingPending notice: PendingNotice?) async throws {
        try await Task.sleep(for: delay)
        self.snapshot = snapshot
        writeCompleted = true
    }
    func recordCompletedFocus(
        _ session: FocusSession,
        advancingTo snapshot: Snapshot,
        markingPending notice: PendingNotice?
    ) async throws {
        try await Task.sleep(for: delay)
        self.snapshot = snapshot
        writeCompleted = true
    }
    func loadHistory() async throws -> HistoryLoadResult { HistoryLoadResult(sessions: [], hadDamagedRecords: false) }
    func setNoticePending(_ notice: PendingNotice, _ isPending: Bool) async throws {}
    func pendingNotices() async throws -> Set<PendingNotice> { [] }
}

@MainActor
@Suite("SessionPersistenceCoordinator — cancellation and exit flush (flow 4)")
struct SessionPersistenceCancelExitTests {

    @Test("cancelling overwrites the single live-snapshot row to idle; a real relaunch reads it back with no resurrected timer (AC-07)")
    func cancelThenRelaunchReadsIdleBack() async throws {
        let config = ModelConfiguration(schema: Schema(versionedSchema: SchemaV1.self), isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: Schema(versionedSchema: SchemaV1.self),
            migrationPlan: SessionSchemaMigrationPlan.self,
            configurations: config
        )
        let store = SessionStore(container: container)

        // "Session 1": start a focus, then cancel it.
        let clock1 = TestClock()
        let controller1 = SessionController(clock: clock1)
        let coordinator1 = SessionPersistenceCoordinator(store: store)
        coordinator1.attach(to: controller1)
        controller1.start(focusDuration: .seconds(1500), title: nil)
        try await Task.sleep(for: .milliseconds(20))
        controller1.cancel()
        try await Task.sleep(for: .milliseconds(20))

        // Exactly one live-snapshot row must exist — never a second, whatever the state.
        let context = ModelContext(container)
        let rows = try context.fetch(FetchDescriptor<StoredLiveSnapshot>())
        #expect(rows.count == 1)

        // "Relaunch": a fresh controller + coordinator sharing the same real store.
        let clock2 = TestClock()
        let controller2 = SessionController(clock: clock2)
        let coordinator2 = SessionPersistenceCoordinator(store: store)
        coordinator2.attach(to: controller2)
        await coordinator2.restore()

        if case .idle = controller2.state {} else {
            Issue.record("expected idle after relaunch, got \(controller2.state) — a stale session resurrected")
        }
    }

    @Test("flushBeforeExit awaits the write's completion before returning")
    func flushBeforeExitAwaitsCompletion() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        let store = SlowSessionStoring()
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)
        controller.start(focusDuration: .seconds(1500), title: nil)
        try await Task.sleep(for: .milliseconds(20))

        await coordinator.flushBeforeExit()

        let completed = await store.writeCompleted
        #expect(completed, "flushBeforeExit must not return until the underlying write has actually landed")
    }
}
