import Testing
import Foundation
import FocusCore
@testable import FocusBar

/// T5: SettingsController — staged edits, commit-on-close, preset selection.
@Suite("SettingsController")
struct SettingsControllerTests {

    actor MockSettingsStoring: SettingsStoring {
        private(set) var saveCallCount = 0
        private(set) var lastSaved: AppSettings?
        private var stored: AppSettings?

        func loadSettings() throws -> AppSettings? { stored }
        func saveSettings(_ settings: AppSettings) throws {
            saveCallCount += 1
            lastSaved = settings
            stored = settings
        }
    }

    private func makeLoaded(
        focusDuration: Duration = .seconds(3000),
        shortBreakDuration: Duration = .seconds(600),
        longBreakDuration: Duration = .seconds(1800),
        focusesBeforeLongBreak: Int = 3,
        overtimeEnabled: Bool = true,
        autoStartEnabled: Bool = false
    ) -> AppSettings {
        AppSettings(
            focusDuration: focusDuration, shortBreakDuration: shortBreakDuration,
            longBreakDuration: longBreakDuration, focusesBeforeLongBreak: focusesBeforeLongBreak,
            overtimeEnabled: overtimeEnabled, autoStartEnabled: autoStartEnabled
        )
    }

    @MainActor
    @Test("a loaded rhythm at launch is exposed unchanged, with no re-entry required (AC-02)")
    func loadedRhythmExposedUnchanged() {
        let loaded = makeLoaded()
        let controller = SettingsController(loaded: loaded)
        #expect(controller.focusDuration == loaded.focusDuration)
        #expect(controller.shortBreakDuration == loaded.shortBreakDuration)
        #expect(controller.longBreakDuration == loaded.longBreakDuration)
        #expect(controller.focusesBeforeLongBreak == loaded.focusesBeforeLongBreak)
        #expect(controller.overtimeEnabled == loaded.overtimeEnabled)
        #expect(controller.autoStartEnabled == loaded.autoStartEnabled)
    }

    @MainActor
    @Test("selecting a preset adopts its four numbers immediately and leaves the two toggles untouched (AC-01)")
    func selectingPresetAdoptsFourNumbers() {
        let controller = SettingsController(loaded: makeLoaded(overtimeEnabled: false, autoStartEnabled: true))
        controller.selectPreset(.classic)
        #expect(controller.focusDuration == RhythmPreset.classic.focusDuration)
        #expect(controller.shortBreakDuration == RhythmPreset.classic.shortBreakDuration)
        #expect(controller.longBreakDuration == RhythmPreset.classic.longBreakDuration)
        #expect(controller.focusesBeforeLongBreak == RhythmPreset.classic.focusesBeforeLongBreak)
        // toggles exactly as they were
        #expect(controller.overtimeEnabled == false)
        #expect(controller.autoStartEnabled == true)
    }

    @MainActor
    @Test("returning to a preset from Custom replaces all four numbers and shows that preset active again (AC-05)")
    func returningToPresetFromCustom() {
        let controller = SettingsController(loaded: makeLoaded())
        controller.setFocusDuration(.seconds(37 * 60)) // now Custom
        #expect(controller.activeRhythm == .custom)

        controller.selectPreset(.sprint)
        #expect(controller.activeRhythm == .preset(.sprint))
        #expect(controller.focusDuration == RhythmPreset.sprint.focusDuration)
        #expect(controller.shortBreakDuration == RhythmPreset.sprint.shortBreakDuration)
        #expect(controller.longBreakDuration == RhythmPreset.sprint.longBreakDuration)
        #expect(controller.focusesBeforeLongBreak == RhythmPreset.sprint.focusesBeforeLongBreak)
    }

    @MainActor
    @Test("edits stay staged in memory until the window closes, at which point exactly one commit is made")
    func editsStageUntilCommitOnClose() async {
        let store = MockSettingsStoring()
        let controller = SettingsController(loaded: makeLoaded())
        controller.onCommit = { settings in
            try? await store.saveSettings(settings)
            return true
        }

        controller.setFocusDuration(.seconds(1800))
        controller.setOvertimeEnabled(false)
        // no commit yet — nothing staged has reached the store
        #expect(await store.saveCallCount == 0)

        await controller.commitOnClose()

        #expect(await store.saveCallCount == 1)
        #expect(await store.lastSaved?.focusDuration == .seconds(1800))
        #expect(await store.lastSaved?.overtimeEnabled == false)
    }
}
