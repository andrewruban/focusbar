import Testing
import Foundation
import FocusCore
@testable import FocusBar

/// A call-recording double for SessionStoring — proves what the coordinator does, not what a
/// real store does (that's Packages/FocusData's own suite, T5).
actor SpySessionStoring: SessionStoring {
    private(set) var savedSnapshots: [Snapshot] = []
    private(set) var recordedSessions: [(FocusSession, Snapshot)] = []
    private(set) var noticeChanges: [(PendingNotice, Bool)] = []
    var stubbedSnapshot: Snapshot?
    var stubbedHistory = HistoryLoadResult(sessions: [], hadDamagedRecords: false)
    var shouldThrowOnWrite = false

    struct Failure: Error {}

    func loadLiveSnapshot() async throws -> Snapshot? { stubbedSnapshot }

    func saveLiveSnapshot(_ snapshot: Snapshot) async throws {
        if shouldThrowOnWrite { throw Failure() }
        savedSnapshots.append(snapshot)
    }

    func recordCompletedFocus(_ session: FocusSession, advancingTo snapshot: Snapshot) async throws {
        if shouldThrowOnWrite { throw Failure() }
        recordedSessions.append((session, snapshot))
    }

    func loadHistory() async throws -> HistoryLoadResult { stubbedHistory }

    func setNoticePending(_ notice: PendingNotice, _ isPending: Bool) async throws {
        noticeChanges.append((notice, isPending))
    }

    func pendingNotices() async throws -> Set<PendingNotice> {
        Set(noticeChanges.filter(\.1).map(\.0))
    }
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
