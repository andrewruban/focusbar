import Testing
import AppKit
import SwiftUI
@testable import FocusBar

/// first-run-onboarding T7 (spec AC-01, AC-03, AC-08; SAD §8 "Activation of an agent app"): the
/// welcome's window. The app's activation is injected, as in `SettingsWindowController`, so no test
/// activates the test host; the window's on-screen frame is not asserted, since this host leaves a
/// shown window's content one point wide (`SettingsWindowControllerTests`' sizing test).
@MainActor
@Suite("WelcomeWindowController — the window (first-run-onboarding T7)", .serialized)
struct WelcomeWindowControllerTests {

    @MainActor
    final class Rig {
        let welcome: WelcomeRig
        let model: WelcomeModel
        let sut: WelcomeWindowController
        private(set) var activations = 0

        init() async {
            welcome = await WelcomeRig()
            model = welcome.openWelcome()
            sut = WelcomeWindowController(model: model)
            sut.activateApp = { [unowned self] in activations += 1 }
        }

        func returnKey(in window: NSWindow) -> NSEvent {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                             windowNumber: window.windowNumber, context: nil, characters: "\r",
                             charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36)!
        }
    }

    @Test("show() hosts the page at its own size, titled, and activates the app once")
    func showHostsThePage() async throws {
        let rig = await Rig()
        defer { rig.sut.close() }
        rig.sut.show()
        let window = try #require(rig.sut.window)
        #expect(window.title == WelcomeView.title)
        #expect(rig.activations == 1)
        #expect(rig.sut.isOpen)
        let hosting = try #require(window.contentViewController as? NSHostingController<AnyView>)
        #expect(abs(hosting.sizeThatFits(in: .zero).width - WelcomeWindowLayout.contentWidth) < 0.5)
        rig.sut.show()
        #expect(rig.sut.window === window, "one window, reused")
    }

    @Test("closing the window ends the welcome as Skip, once")
    func closeIsSkip() async throws {
        let rig = await Rig()
        rig.sut.show()
        let window = try #require(rig.sut.window)
        #expect(rig.sut.windowShouldClose(window))
        #expect(rig.welcome.endings == [.skipped])
        rig.sut.close()
        #expect(rig.welcome.endings == [.skipped], "closing after the ending ends nothing again")
        #expect(!rig.sut.isOpen)
    }

    @Test("Escape skips")
    func escapeSkips() async throws {
        let rig = await Rig()
        defer { rig.sut.close() }
        rig.sut.show()
        let window = try #require(rig.sut.window)
        window.cancelOperation(nil)
        #expect(rig.welcome.endings == [.skipped])
    }

    @Test("Return starts")
    func returnStarts() async throws {
        let rig = await Rig()
        defer { rig.sut.close() }
        rig.sut.show()
        let window = try #require(rig.sut.window)
        window.isKeyForKeys = { _ in true }      // the host never makes it key
        #expect(window.performKeyEquivalent(with: rig.returnKey(in: window)))
        #expect(await eventually { rig.welcome.endings == [.started(WelcomeStartOutcome())] })
    }

    @Test("Return pressed while another window is key ends nothing (review 2026-12-20, F1)")
    func returnElsewhereEndsNothing() async throws {
        let rig = await Rig()
        defer { rig.sut.close() }
        rig.sut.show()
        let window = try #require(rig.sut.window)
        // The default check is the window's own key state (the host makes a window key or not
        // depending on whether its app happens to be active, so that state is read, not assumed).
        #expect(window.isKeyForKeys(window) == window.isKeyWindow)
        window.isKeyForKeys = { _ in false }     // the settings window has the key focus
        #expect(!window.performKeyEquivalent(with: rig.returnKey(in: window)), "not handled here")
        try await Task.sleep(for: .milliseconds(50))
        #expect(rig.welcome.endings.isEmpty)
        #expect(rig.sut.isOpen)
    }

    @Test("becoming key again re-reads the notifications row, so an answer given meanwhile drops the button (AC-04; review 2026-12-20, F3)")
    func becomingKeyRereadsNotifications() async throws {
        let rig = await Rig()
        defer { rig.sut.close() }
        let fake = try #require(rig.welcome.notifications as? FakeWelcomeNotifications)
        await rig.model.loadNotificationState()
        #expect(rig.model.offersNotificationButton, "sanity: not asked when it opened")
        rig.sut.show()
        let window = try #require(rig.sut.window)

        fake.state = .allowed            // e.g. a focus started from the popover, and macOS asked
        rig.sut.windowDidBecomeKey(Notification(name: NSWindow.didBecomeKeyNotification, object: window))
        #expect(await eventually { rig.model.notificationState == .allowed })
        #expect(!rig.model.offersNotificationButton)
        #expect(fake.requests == 0, "re-reading never asks")
    }

    @Test("bringing it forward keeps the choices made so far and activates the app")
    func bringToFrontKeepsChoices() async throws {
        let rig = await Rig()
        defer { rig.sut.close() }
        rig.sut.bringToFront()
        #expect(rig.activations == 0, "nothing to bring forward before it is shown")
        rig.sut.show()
        let window = try #require(rig.sut.window)
        rig.model.choices.preset = .sprint
        rig.model.choices.showsDockIcon = true
        rig.sut.bringToFront()
        #expect(rig.activations == 2)
        #expect(rig.sut.window === window)
        #expect(rig.model.choices.preset == .sprint && rig.model.choices.showsDockIcon)
        #expect(rig.welcome.endings.isEmpty)
    }
}
