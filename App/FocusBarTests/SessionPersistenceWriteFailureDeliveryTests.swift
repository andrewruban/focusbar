import Testing
import Foundation
import FocusCore
@testable import FocusBar

/// AC-10: "after two consecutive failed saves the Engineer is told plainly that this session
/// currently cannot be saved — FocusBar never silently presents an unsaved session as a protected
/// one." Two defects made that undeliverable in the exact situation it exists for (F03), and a
/// third told the Engineer the wrong thing entirely (F08).
@MainActor
@Suite("AC-10 notice actually reaches the Engineer (F03, F08)")
struct SessionPersistenceWriteFailureDeliveryTests {

    private func startedCoordinator(_ store: SpySessionStoring)
        -> (SessionController, SessionPersistenceCoordinator, TestClock) {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)
        return (controller, coordinator, clock)
    }

    @Test("on a wholly unwritable store the notice is still shown, from memory")
    func noticeSurvivesAnUnwritableStore() async throws {
        let store = SpySessionStoring()
        // Disk full / read-only volume: the snapshot write fails AND so does the notice write.
        await store.setShouldThrowOnWrite(true)
        await store.setShouldThrowOnNoticeWrite(true)
        let (controller, coordinator, _) = startedCoordinator(store)

        controller.start(focusDuration: .seconds(1500), title: nil)
        try await Task.sleep(for: .milliseconds(30))
        controller.pause()
        try await Task.sleep(for: .milliseconds(30))

        #expect(coordinator.consecutiveFailures >= 2)
        await coordinator.refreshPendingNotice()
        #expect(coordinator.pendingNotice == .writeFailure,
                "the Engineer must be told even when the notice itself cannot be persisted")
        withExtendedLifetime(controller) {}
    }

    @Test("the durable notice write is retried past the second failure")
    func noticeWriteIsRetriedAfterTwo() async throws {
        let store = SpySessionStoring()
        await store.setShouldThrowOnWrite(true)
        await store.setShouldThrowOnNoticeWrite(true)
        let (controller, coordinator, _) = startedCoordinator(store)

        controller.start(focusDuration: .seconds(1500), title: nil)
        try await Task.sleep(for: .milliseconds(25))
        controller.pause()
        try await Task.sleep(for: .milliseconds(25))
        let attemptsAtTwo = await store.noticeWriteAttempts

        controller.resume()
        try await Task.sleep(for: .milliseconds(25))
        controller.pause()
        try await Task.sleep(for: .milliseconds(25))

        #expect(coordinator.consecutiveFailures >= 4)
        #expect(await store.noticeWriteAttempts > attemptsAtTwo,
                "a store that recovers at failure 5 must still get the notice persisted")
        withExtendedLifetime(controller) {}
    }

    @Test("a history READ failure is never reported as a write failure")
    func historyReadFailureIsNotAWriteFailure() async throws {
        let store = SpySessionStoring()
        await store.setStubbedHistoryError(SpySessionStoring.Failure())
        let (controller, coordinator, _) = startedCoordinator(store)

        // Writes are perfectly healthy here — only the history read fails.
        await coordinator.restore()
        await coordinator.restore()

        #expect(coordinator.consecutiveFailures == 0,
                "a failed loadHistory must not feed the AC-10 write-failure counter")
        await coordinator.refreshPendingNotice()
        #expect(coordinator.pendingNotice != .writeFailure,
                "telling the Engineer the session can't be SAVED when writes are fine is a lie")
        withExtendedLifetime(controller) {}
    }
}
