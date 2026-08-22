import Testing
import AppKit
import SwiftUI
import FocusCore
@testable import FocusBar

/// T12 — the singleton settings NSWindow (AC-01b).
@MainActor
@Suite("SettingsWindowController")
struct SettingsWindowControllerTests {

    private func makeSettingsController() -> SettingsController {
        SettingsController(loaded: AppSettings(
            focusDuration: .seconds(1500), shortBreakDuration: .seconds(300),
            longBreakDuration: .seconds(900), focusesBeforeLongBreak: 4,
            overtimeEnabled: true, autoStartEnabled: false
        ))
    }

    @Test("no window exists before the first show()")
    func noWindowBeforeFirstShow() {
        let sut = SettingsWindowController(settingsController: makeSettingsController()) {
            AnyView(EmptyView())
        }
        #expect(!sut.hasWindow)
    }

    @Test("invoking show() twice reuses and brings forward the same window, not a second one")
    func showTwiceReusesTheSameWindow() {
        let sut = SettingsWindowController(settingsController: makeSettingsController()) {
            AnyView(EmptyView())
        }

        sut.show()
        let first = sut.window
        #expect(first != nil)

        sut.show()
        let second = sut.window
        #expect(first === second, "a second invocation must reuse the same NSWindow instance, never open a second one")
    }

    @Test("show() actually takes keyboard focus, not merely a window that COULD (review 2026-08-22, F19)")
    func windowBecomesKeyOnShow() {
        let sut = SettingsWindowController(settingsController: makeSettingsController()) {
            AnyView(EmptyView())
        }
        sut.show()
        // `canBecomeKey` is a static property of any titled NSWindow and stays true even if
        // `show()` never called `makeKeyAndOrderFront` — `isKeyWindow` is the actual outcome AC-01b
        // requires ("taking focus"), not merely the window's own eligibility to receive it.
        #expect(sut.window?.isKeyWindow == true)
        #expect(sut.window?.isVisible == true)
    }

    @Test("closing the window runs the SettingsController commit-on-close path exactly once")
    func closingRunsCommitOnClose() async throws {
        let settingsController = makeSettingsController()
        var commitCount = 0
        settingsController.onCommit = { _ in commitCount += 1 }
        let sut = SettingsWindowController(settingsController: settingsController) {
            AnyView(EmptyView())
        }
        sut.show()

        sut.window?.performClose(nil)
        try await Task.sleep(for: .milliseconds(50))

        #expect(commitCount == 1)
    }

    @Test("the app's activation policy (no Dock icon) is unaffected by the window opening or closing")
    func activationPolicyUnaffected() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let sut = SettingsWindowController(settingsController: makeSettingsController()) {
            AnyView(EmptyView())
        }

        sut.show()
        #expect(app.activationPolicy() == .accessory)

        sut.window?.performClose(nil)
        #expect(app.activationPolicy() == .accessory)
    }
}
