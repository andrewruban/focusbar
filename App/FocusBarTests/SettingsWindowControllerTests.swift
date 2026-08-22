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

    @Test("the window is key-able so it can take keyboard focus on open")
    func windowCanBecomeKey() {
        let sut = SettingsWindowController(settingsController: makeSettingsController()) {
            AnyView(EmptyView())
        }
        sut.show()
        #expect(sut.window?.canBecomeKey == true)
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
