import Testing
import Foundation
import FocusCore
@testable import FocusBar

/// T13 — the settings form's testable seam (mirrors `FocusPickerModel`'s role behind
/// `FocusPickerView`): text-field validation, preset selection, and the timing/restored-diff copy.
@MainActor
@Suite("SettingsFormModel")
struct SettingsFormModelTests {

    private func makeController(
        focusDuration: Duration = .seconds(3000),
        shortBreakDuration: Duration = .seconds(600),
        longBreakDuration: Duration = .seconds(1800),
        focusesBeforeLongBreak: Int = 3,
        overtimeEnabled: Bool = true,
        autoStartEnabled: Bool = false
    ) -> SettingsController {
        SettingsController(loaded: AppSettings(
            focusDuration: focusDuration, shortBreakDuration: shortBreakDuration,
            longBreakDuration: longBreakDuration, focusesBeforeLongBreak: focusesBeforeLongBreak,
            overtimeEnabled: overtimeEnabled, autoStartEnabled: autoStartEnabled
        ))
    }

    @Test("an invalid duration is refused inline with the plain-language message, and the controller is untouched (AC-03)")
    func invalidDurationRefusedInline() {
        let controller = makeController()
        let model = SettingsFormModel(controller: controller)

        model.focusText = "-5"
        model.commitFocusText()

        #expect(model.focusError == RhythmDurationValidator.errorMessage)
        #expect(controller.focusDuration == .seconds(3000), "an invalid commit must never reach the controller")
    }

    @Test("a valid duration clears the error and reaches the controller")
    func validDurationCommits() {
        let controller = makeController()
        let model = SettingsFormModel(controller: controller)

        model.focusText = "10"
        model.commitFocusText()

        #expect(model.focusError == nil)
        #expect(controller.focusDuration == .seconds(600))
    }

    @Test("a sub-1 threshold is blocked, naming the rule (AC-04)")
    func subOneThresholdBlocked() {
        let controller = makeController()
        let model = SettingsFormModel(controller: controller)

        model.thresholdText = "0"
        model.commitThresholdText()

        #expect(model.thresholdError == LongBreakThresholdValidator.errorMessage)
        #expect(controller.focusesBeforeLongBreak == 3, "an invalid commit must never reach the controller")
    }

    @Test("the active preset or Custom updates live as fields change (AC-01/AC-05)")
    func activePresetUpdatesLive() {
        let controller = makeController()
        let model = SettingsFormModel(controller: controller)

        model.selectPreset(.classic)
        #expect(model.activeRhythm == .preset(.classic))
        #expect(model.focusText == "25", "selecting a preset must refresh the displayed text too")

        model.focusText = "99"
        model.commitFocusText()
        #expect(model.activeRhythm == .custom)
    }

    @Test("selecting a preset clears any stale field error")
    func selectingPresetClearsStaleError() {
        let controller = makeController()
        let model = SettingsFormModel(controller: controller)
        model.focusText = "-1"
        model.commitFocusText()
        #expect(model.focusError != nil)

        model.selectPreset(.sprint)
        #expect(model.focusError == nil)
    }
}

@Suite("Settings timing note copy")
struct SettingsTimingNoteCopyTests {

    @Test("the next-segment and next-boundary notes are worded distinctly (AC-06/AC-07)")
    func notesAreDistinct() {
        #expect(SettingsTimingNoteFormatter.nextSegmentNote != SettingsTimingNoteFormatter.nextBoundaryNote)
    }
}

@Suite("RestoredRhythmField display copy (AC-09)")
struct RestoredRhythmFieldDisplayTests {

    @Test("every field has a non-empty display name, and auto-start is not among the cases at all")
    func everyFieldHasADisplayName() {
        for field in RestoredRhythmField.allCases {
            #expect(!field.displayName.isEmpty)
        }
        // Structural guarantee, not a runtime check: RestoredRhythmField has no autoStart case
        // (SessionController.swift) — there is nothing to exclude here because it was never a
        // candidate in the first place (AC-09).
        #expect(RestoredRhythmField.allCases.count == 5)
    }
}
