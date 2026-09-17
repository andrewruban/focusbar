import Testing
import Foundation
import UserNotifications
import FocusCore
@testable import FocusBar

/// T5 (AC-07b, AC-09): the auto-start-chained informational branch, and the stale-action no-op.
@MainActor
@Suite("NotificationManager — staleness + informational branch (T5)")
struct NotificationManagerStalenessTests {

    @Test("auto-start chaining straight into a running break delivers an INFORMATIONAL notification — no actionable token (AC-07b)")
    func chainedIntoBreakIsInformational() async {
        let fake = FakeUserNotificationCentering()
        let sut = NotificationManager(center: fake)

        await sut.handleLiveCompletion(resultingState: .breakRunning(.shortBreak, remaining: .seconds(300)))

        #expect(fake.addedRequests.count == 1)
        #expect(fake.addedRequests.first?.content.categoryIdentifier == "session-flow.informational")
        #expect(sut.currentActionableNotificationID == nil, "an informational notification must never be actionable")
    }

    @Test("auto-start chaining straight into the next focus delivers an INFORMATIONAL notification — no actionable token (AC-07b)")
    func chainedIntoFocusIsInformational() async {
        let fake = FakeUserNotificationCentering()
        let sut = NotificationManager(center: fake)

        await sut.handleLiveCompletion(resultingState: .focus(remaining: .seconds(1500)))

        #expect(fake.addedRequests.count == 1)
        #expect(fake.addedRequests.first?.content.categoryIdentifier == "session-flow.informational")
        #expect(sut.currentActionableNotificationID == nil)
    }

    @Test("the informational category carries no actions at all")
    func informationalCategoryHasNoActions() {
        let fake = FakeUserNotificationCentering()
        _ = NotificationManager(center: fake)

        let informational = fake.registeredCategories.first { $0.identifier == "session-flow.informational" }
        #expect(informational?.actions.isEmpty == true)
    }

    @Test("tapping the action on the CURRENT actionable notification issues the matching command")
    func tappingCurrentNotificationIssuesCommand() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        controller.applyCommittedSettings(
            AppSettings(
                focusDuration: .seconds(1), shortBreakDuration: .seconds(300), longBreakDuration: .seconds(900),
                focusesBeforeLongBreak: 4, overtimeEnabled: false, autoStartEnabled: false
            ),
            isLaunchSeed: true
        )
        controller.start(focusDuration: .seconds(1), title: nil)
        clock.advance(by: .seconds(1))
        controller.tick() // -> .awaitingNext(next: .shortBreak)

        let fake = FakeUserNotificationCentering()
        let sut = NotificationManager(center: fake)
        sut.controller = controller

        await sut.handleLiveCompletion(resultingState: controller.state)
        let notificationID = try #require(sut.currentActionableNotificationID)

        sut.handleTappedAction(notificationID: notificationID, actionIdentifier: NotificationManager.startNextActionIdentifier)

        guard case .breakRunning = controller.state else {
            Issue.record("expected the tap to issue startNext(), landing in .breakRunning; got \(controller.state)"); return
        }
    }

    @Test("tapping a STALE notification (superseded by a later transition of any origin) is a no-op — no command issued (AC-09)")
    func tappingStaleNotificationIsANoOp() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        controller.applyCommittedSettings(
            AppSettings(
                focusDuration: .seconds(1), shortBreakDuration: .seconds(300), longBreakDuration: .seconds(900),
                focusesBeforeLongBreak: 4, overtimeEnabled: false, autoStartEnabled: false
            ),
            isLaunchSeed: true
        )
        let store = SpySessionStoring()
        let coordinator = SessionPersistenceCoordinator(store: store)
        let fake = FakeUserNotificationCentering()
        let sut = NotificationManager(center: fake)
        sut.controller = controller
        coordinator.addObserver { state, session, origin in sut.observe(state, session, origin) }
        coordinator.attach(to: controller)

        controller.start(focusDuration: .seconds(1), title: "session A")
        clock.advance(by: .seconds(1))
        controller.tick() // -> .awaitingNext(next: .shortBreak) — "session A"'s completion, fanned out through the coordinator
        try await Task.sleep(for: .milliseconds(30))
        let staleNotificationID = try #require(sut.currentActionableNotificationID)

        // Meanwhile the Engineer cancels manually — no new live completion, just an ordinary
        // (.command-origin) transition — which the SAME fan-out path invalidates the token through.
        controller.cancel()
        try await Task.sleep(for: .milliseconds(30))

        sut.handleTappedAction(notificationID: staleNotificationID, actionIdentifier: NotificationManager.startNextActionIdentifier)

        #expect(controller.state == .idle, "the stale tap must not have chained startNext() — the engine stays exactly where cancel() left it")
    }

    @Test("a second live completion invalidates the previous notification's token, even before any tap (AC-09)")
    func secondLiveCompletionInvalidatesThePrevious() async throws {
        let fake = FakeUserNotificationCentering()
        let sut = NotificationManager(center: fake)

        await sut.handleLiveCompletion(resultingState: .awaitingNext(next: .shortBreak))
        let firstID = try #require(sut.currentActionableNotificationID)

        await sut.handleLiveCompletion(resultingState: .awaitingNext(next: .focus))
        let secondID = try #require(sut.currentActionableNotificationID)

        #expect(firstID != secondID)
        sut.handleTappedAction(notificationID: firstID, actionIdentifier: NotificationManager.startNextActionIdentifier)
        #expect(sut.currentActionableNotificationID == secondID, "the stale (first) tap must not have cleared the SECOND, still-current token")
    }

    @Test("tapping an informational notification's (nonexistent) action is a no-op — there is no token to match")
    func tappingInformationalNotificationIsANoOp() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        let fake = FakeUserNotificationCentering()
        let sut = NotificationManager(center: fake)
        sut.controller = controller

        await sut.handleLiveCompletion(resultingState: .breakRunning(.shortBreak, remaining: .seconds(300)))
        let informationalID = try #require(fake.addedRequests.first?.identifier)

        sut.handleTappedAction(notificationID: informationalID, actionIdentifier: NotificationManager.startNextActionIdentifier)

        #expect(controller.state == .idle, "an informational notification was never actionable — tapping it must never issue a command")
    }
}
