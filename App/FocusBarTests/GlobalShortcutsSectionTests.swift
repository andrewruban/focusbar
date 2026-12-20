import Testing
import AppKit
import SwiftUI
import FocusCore
@testable import FocusBar

/// T10 — global-hotkeys AC-06, AC-07, AC-08, AC-12: the settings window's "Global shortcuts"
/// section model.
@MainActor
@Suite("Global shortcuts settings section", .timeLimit(.minutes(1)))
struct GlobalShortcutsSectionTests {

    @MainActor
    struct Rig {
        let throwaway = ThrowawayAppChromePreferences()
        let labelsProvider = FixedKeyLabelProvider()
        let shortcuts: GlobalShortcutControllerTests.Rig
        let model: GlobalShortcutsSettingsModel

        init(prepare: (UserDefaultsAppChromePreferences) -> Void = { _ in }) async {
            shortcuts = await GlobalShortcutControllerTests.Rig()
            prepare(throwaway.preferences)
            model = GlobalShortcutsSettingsModel(
                preferences: throwaway.preferences, shortcuts: shortcuts.sut,
                labels: ShortcutLabels(provider: labelsProvider)
            )
        }
    }

    @Test("the switch is on by default and applying it claims both combinations")
    func defaultsOn() async {
        let rig = await Rig()
        defer { rig.throwaway.discard() }
        #expect(rig.model.isOn)
        rig.model.apply()
        #expect(rig.shortcuts.registrar.held == Set(GlobalShortcut.allCases))
    }

    @Test("turning it off saves at once and releases both; on saves and claims again")
    func savesAtOnce() async {
        let rig = await Rig()
        defer { rig.throwaway.discard() }
        rig.model.apply()
        rig.model.setOn(false)
        #expect(rig.throwaway.defaults.object(forKey: FocusBarPreferenceKeys.globalShortcutsEnabled) as? Bool == false)
        #expect(rig.shortcuts.registrar.held.isEmpty)
        rig.model.setOn(true)
        #expect(rig.throwaway.defaults.object(forKey: FocusBarPreferenceKeys.globalShortcutsEnabled) as? Bool == true)
        #expect(rig.shortcuts.registrar.held == Set(GlobalShortcut.allCases))
        #expect(FocusBarPreferenceKeys.all.contains(FocusBarPreferenceKeys.globalShortcutsEnabled),
                "listed for the reset to clear")
    }

    @Test("a saved off is read back at the next launch")
    func offIsRemembered() async {
        let rig = await Rig { $0.globalShortcutsEnabled = false }
        defer { rig.throwaway.discard() }
        #expect(!rig.model.isOn)
        rig.model.apply()
        #expect(rig.shortcuts.registrar.held.isEmpty)
    }

    @Test("lists both shortcuts with their action and Latin-layout combination, following a layout change")
    func rowsAndLabels() async {
        let rig = await Rig()
        defer { rig.throwaway.discard() }
        rig.model.apply()
        #expect(rig.model.rows.map(\.action) == [GlobalShortcutsSettingsModel.startPauseAction,
                                                  GlobalShortcutsSettingsModel.finishAction])
        #expect(rig.model.rows.map(\.combination) == ["⌃⌥⌘P", "⌃⌥⌘F"])
        rig.labelsProvider.change(to: [0x23: "l", 0x03: "u"])   // Dvorak
        #expect(rig.model.rows.map(\.combination) == ["⌃⌥⌘L", "⌃⌥⌘U"])
        #expect(GlobalShortcutsSettingsModel.finishAction.contains("twice"), "finish needs a second press")
    }

    @Test("an unavailable shortcut is named with its reason; the other stays available", arguments: [
        (ShortcutAvailability.refusedBySystem, GlobalShortcutsSettingsModel.refusedText),
        (.clashesWithSystemShortcut, GlobalShortcutsSettingsModel.clashText),
    ])
    func unavailableReason(outcome: ShortcutAvailability, text: String) async {
        let rig = await Rig()
        defer { rig.throwaway.discard() }
        rig.shortcuts.registrar.outcomes[.finish] = outcome
        rig.model.apply()
        #expect(rig.model.rows[0].status == nil)
        #expect(rig.model.rows[1].status == text)
        #expect(text.contains("another app") || text.contains("macOS"))
    }

    @Test("while off, no row claims availability or unavailability")
    func offRowsHaveNoStatus() async {
        let rig = await Rig()
        defer { rig.throwaway.discard() }
        rig.shortcuts.registrar.outcomes[.finish] = .refusedBySystem
        rig.model.apply()
        rig.model.setOn(false)
        #expect(rig.model.rows.allSatisfy { $0.status == nil })
    }

    @Test("says that shortcuts may not work during protected typing")
    func protectedTyping() {
        #expect(GlobalShortcutsSettingsModel.protectedTypingText.contains("may not work"))
        #expect(GlobalShortcutsSettingsModel.protectedTypingText.contains("password"))
        #expect(GlobalShortcutsSettingsModel.protectedTypingText.contains("secure keyboard entry"))
    }

    @Test("re-reading after a reset turns the shortcuts back on and claims them")
    func reloadAfterReset() async {
        let rig = await Rig { $0.globalShortcutsEnabled = false }
        defer { rig.throwaway.discard() }
        rig.model.apply()
        rig.throwaway.preferences.clearFocusBarPreferences()
        rig.model.reloadFromPreferences()
        #expect(rig.model.isOn)
        #expect(rig.shortcuts.registrar.held == Set(GlobalShortcut.allCases))
    }

    @Test("the settings window renders the section when given the model")
    func rendersInTheSettingsWindow() async {
        let rig = await Rig()
        defer { rig.throwaway.discard() }
        let settings = SettingsController(loaded: SessionPersistenceCoordinator.firstLaunchSettings)
        func height(_ model: GlobalShortcutsSettingsModel?) -> CGFloat {
            let host = NSHostingView(rootView: SettingsView(
                model: SettingsFormModel(controller: settings), sessionController: rig.shortcuts.session,
                storedRhythmAtLaunch: settings.stagedSettings, persistence: nil,
                notificationSoundModel: nil, worklogModel: nil, appChrome: nil, globalShortcuts: model))
            host.layout()
            return host.fittingSize.height
        }
        #expect(height(rig.model) > height(nil))
    }
}
