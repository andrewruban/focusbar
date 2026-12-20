import Testing
import Foundation
import UserNotifications
@testable import FocusBar

/// first-run-onboarding T3 (ADR-0005; spec AC-04): the welcome's notifications row reads macOS's
/// answer and asks through the same one-shot a focus start spends, so FocusBar never asks twice in a
/// launch by itself (session-flow AC-10) and the welcome asks nothing unless its button is chosen.
@MainActor
@Suite("NotificationManager — the welcome's permission row (first-run-onboarding T3)")
struct NotificationManagerWelcomeTests {

    @Test("macOS's authorization status maps to what the row shows", arguments: [
        (UNAuthorizationStatus.notDetermined, NotificationPermissionState.notAsked),
        (.authorized, .allowed),
        (.provisional, .allowed),
        (.denied, .denied),
    ])
    func stateMapsTheStatus(_ pair: (UNAuthorizationStatus, NotificationPermissionState)) async {
        let center = FakeUserNotificationCentering()
        center.stubbedAuthorizationStatus = pair.0
        let manager = NotificationManager(center: center)
        #expect(await manager.permissionState() == pair.1)
        #expect(center.requestAuthorizationCallCount == 0, "reading the state never asks")
    }

    @Test("the welcome's request asks once, answers with what macOS then reports, and spends the one-shot")
    func welcomeRequestSpendsTheOneShot() async {
        let center = FakeUserNotificationCentering()
        center.stubbedAuthorizationStatus = .authorized
        let manager = NotificationManager(center: center)

        #expect(await manager.requestPermissionFromWelcome() == .allowed)
        #expect(center.requestAuthorizationCallCount == 1)
        #expect(center.lastRequestedOptions == [.alert], "the same options a focus start requests")
        #expect(center.currentAuthorizationStatusCallCount == 1, "the answer is read fresh after the request")

        // What a focus started from the popover calls next: the one-shot is spent, so no second ask.
        await manager.requestPermissionIfNeeded()
        // Nor does choosing the button again.
        #expect(await manager.requestPermissionFromWelcome() == .allowed)
        #expect(center.requestAuthorizationCallCount == 1)
    }

    @Test("after a focus start has asked this launch, the welcome's request asks nothing")
    func focusStartFirstThenWelcome() async {
        let center = FakeUserNotificationCentering()
        center.stubbedAuthorizationStatus = .denied
        let manager = NotificationManager(center: center)
        await manager.requestPermissionIfNeeded()
        #expect(await manager.requestPermissionFromWelcome() == .denied)
        #expect(center.requestAuthorizationCallCount == 1)
    }

    @Test("a request that throws still spends the one-shot and answers with the state macOS reports")
    func throwingRequest() async {
        let center = FakeUserNotificationCentering()
        center.stubbedAuthorizationStatus = .notDetermined
        center.stubbedRequestAuthorizationError = CocoaError(.featureUnsupported)
        let manager = NotificationManager(center: center)
        #expect(await manager.requestPermissionFromWelcome() == .notAsked)
        await manager.requestPermissionIfNeeded()
        #expect(center.requestAuthorizationCallCount == 1)
    }
}
