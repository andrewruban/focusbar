import Testing
import Foundation
@testable import FocusBar

/// app-chrome-settings T7 — the App section's model: the menu-bar format, the Dock icon and open at
/// login (spec AC-01–AC-05, AC-07; ADR-0001, ADR-0005).
@MainActor
@Suite struct AppChromeSettingsModelTests {

    /// A model over throwaway preferences, a login-item double and a recording presentation.
    @MainActor
    struct Rig {
        let prefs = ThrowawayAppChromePreferences()
        let login: FakeLoginItem
        let presentation = RecordingPresentation()
        let model: AppChromeSettingsModel

        init(login: FakeLoginItem = FakeLoginItem(reporting: .off), seed: ((UserDefaultsAppChromePreferences) -> Void)? = nil) {
            self.login = login
            seed?(prefs.preferences)
            model = AppChromeSettingsModel(preferences: prefs.preferences, loginItem: login, presentation: presentation)
        }
    }

    @Test("it starts from the stored choices and asks the login service nothing until a refresh")
    func initialValues() {
        let rig = Rig(login: FakeLoginItem(reporting: .on)) { prefs in
            prefs.showsDockIcon = true
            prefs.menuBarTitleFormat = .timeOnly
        }
        defer { rig.prefs.discard() }

        #expect(rig.model.format == .timeOnly)
        #expect(rig.model.dockIconVisible == true)
        #expect(rig.login.stateQueries == 0, "building the model must not query the login service (spec §6, popover open)")
        #expect(rig.presentation.applied.isEmpty, "main() applied the launch presentation; the model must not re-apply it")
    }

    @Test("every state the system reports is shown on every refresh, never a remembered one (AC-02, AC-04)")
    func refreshShowsEveryReportedState() {
        let rig = Rig()
        defer { rig.prefs.discard() }
        var mismatches = 0
        // Every ordered pair, so a model that kept the previous reading would be caught.
        for before in [LoginItemState.on, .approvalNeeded, .off] {
            for after in [LoginItemState.on, .approvalNeeded, .off] {
                rig.login.reportedState = before
                rig.model.refreshLoginItem()
                if rig.model.loginItemState != before { mismatches += 1 }
                rig.login.reportedState = after
                rig.model.refreshLoginItem()
                if rig.model.loginItemState != after { mismatches += 1 }
            }
        }
        #expect(mismatches == 0)
    }

    @Test("turning open at login on and off shows what macOS then reports (AC-01, AC-02)")
    func turnOnAndOff() {
        let rig = Rig()
        defer { rig.prefs.discard() }

        rig.model.setOpenAtLogin(true)
        #expect(rig.model.loginItemState == .on)
        #expect(rig.model.loginItemMessage == nil)
        rig.model.setOpenAtLogin(false)
        #expect(rig.model.loginItemState == .off)

        rig.login.stateAfterRegister = .approvalNeeded
        rig.model.setOpenAtLogin(true)
        #expect(rig.model.loginItemState == .approvalNeeded, "a registration held for approval is not on")
        #expect(rig.model.loginItemMessage == nil, "approval needed is explained by the state, not reported as a refusal")
    }

    @Test("a refused change shows the state macOS still holds and says so, and nothing else changes (AC-03)")
    func refusedChange() {
        let rig = Rig { prefs in prefs.menuBarTitleFormat = .iconOnly }
        defer { rig.prefs.discard() }

        rig.login.refusesRegister = true
        rig.model.setOpenAtLogin(true)
        #expect(rig.model.loginItemState == .off)
        #expect(rig.model.loginItemMessage == AppChromeSettingsModel.registerRefusedMessage)

        rig.login.reportedState = .on
        rig.login.refusesUnregister = true
        rig.model.refreshLoginItem()
        #expect(rig.model.loginItemMessage == nil, "a refresh replaces the last message")
        rig.model.setOpenAtLogin(false)
        #expect(rig.model.loginItemState == .on)
        #expect(rig.model.loginItemMessage == AppChromeSettingsModel.unregisterRefusedMessage)

        #expect(rig.model.format == .iconOnly && rig.model.dockIconVisible == false)
        #expect(rig.prefs.preferences.menuBarTitleFormat == .iconOnly && rig.prefs.preferences.showsDockIcon == false)
        #expect(rig.presentation.applied.isEmpty)
    }

    @Test("the Dock icon change is applied before returning, remembered, and announced (AC-05)")
    func dockIconChange() {
        let rig = Rig()
        defer { rig.prefs.discard() }
        var changes = 0
        rig.model.onDockIconChange = { changes += 1 }

        rig.model.setDockIconVisible(true)
        #expect(rig.presentation.applied == [.regular])
        #expect(rig.model.dockIconVisible)
        #expect(rig.prefs.preferences.showsDockIcon)
        rig.model.setDockIconVisible(false)
        #expect(rig.presentation.applied == [.regular, .agent])
        #expect(!rig.prefs.preferences.showsDockIcon)
        #expect(changes == 2)
    }

    @Test("the format change is remembered and published to the menu bar (AC-07)")
    func formatChange() {
        let rig = Rig()
        defer { rig.prefs.discard() }
        var published: [MenuBarTitleFormat] = []
        rig.model.onFormatChange = { published.append($0) }

        rig.model.setFormat(.iconOnly)
        #expect(rig.model.format == .iconOnly)
        #expect(rig.prefs.preferences.menuBarTitleFormat == .iconOnly)
        #expect(published == [.iconOnly])
    }

    @Test("the approval action opens the Login Items pane")
    func opensLoginItems() {
        let rig = Rig(login: FakeLoginItem(reporting: .approvalNeeded))
        defer { rig.prefs.discard() }
        rig.model.openLoginItemsSettings()
        #expect(rig.login.openSettingsCalls == 1)
    }

    @Test("after the preferences are cleared, the reset re-seeds the defaults and re-applies them (ADR-0004)")
    func resetToFirstLaunch() {
        let rig = Rig { prefs in
            prefs.showsDockIcon = true
            prefs.menuBarTitleFormat = .timeOnly
        }
        defer { rig.prefs.discard() }
        var published: [MenuBarTitleFormat] = []
        rig.model.onFormatChange = { published.append($0) }

        rig.prefs.preferences.clearFocusBarPreferences()
        rig.model.resetToFirstLaunch()

        #expect(rig.model.format == .iconAndTime)
        #expect(rig.model.dockIconVisible == false)
        #expect(rig.presentation.applied == [.agent])
        #expect(published == [.iconAndTime])
    }

    @Test("the reset announces the Dock icon's removal, and only when it was shown (review 2026-12-19, finding 6)")
    func resetAnnouncesDockRemovalOnlyWhenItChanged() {
        let shown = Rig { prefs in prefs.showsDockIcon = true }
        defer { shown.prefs.discard() }
        var announced = 0
        shown.model.onDockIconChange = { announced += 1 }
        shown.prefs.preferences.clearFocusBarPreferences()
        shown.model.resetToFirstLaunch()
        #expect(announced == 1, "the settings window is brought back after the policy change")

        let hidden = Rig()
        defer { hidden.prefs.discard() }
        var announcedHidden = 0
        hidden.model.onDockIconChange = { announcedHidden += 1 }
        hidden.prefs.preferences.clearFocusBarPreferences()
        hidden.model.resetToFirstLaunch()
        #expect(announcedHidden == 0, "nothing changed, so the window is not pulled forward")
    }
}
