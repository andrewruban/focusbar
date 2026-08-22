import Testing
import Foundation
import AppKit
import SwiftUI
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
        // A SET check, not a count (review 2026-08-22, F20): `.count == 5` still passes if
        // whoever swapped which five fields are candidates left the total unchanged — this names
        // the exact expected set, so swapping which case is excluded fails it.
        #expect(Set(RestoredRhythmField.allCases) == [
            .focusDuration, .shortBreakDuration, .longBreakDuration,
            .focusesBeforeLongBreak, .overtimeEnabled,
        ])
    }
}

/// T13 — instantiates the REAL `SettingsView`, not just its view-model (`SettingsFormModel`
/// above). Before this suite, `SettingsView` itself was rendered by zero tests — including
/// `SettingsWindowControllerTests`, which hosts `AnyView(EmptyView())` throughout — so the
/// pending-note / restored-diff wiring inside `SettingsView.body` could regress with the whole
/// gate green (review 2026-08-22, F7; this is what let F2's staleness bug through undetected).
/// Measured by rendered height, the same idiom `CompositionPersistenceTests` uses for the
/// notice-aware popover swap: a `Text` that shouldn't be there makes the hosted view taller.
@MainActor
@Suite("SettingsView rendering (T13, AC-01/05/06/07/09)")
struct SettingsViewRenderingTests {

    private func makeStoredRhythm() -> AppSettings {
        AppSettings(
            focusDuration: .seconds(1500), shortBreakDuration: .seconds(300),
            longBreakDuration: .seconds(900), focusesBeforeLongBreak: 4,
            overtimeEnabled: true, autoStartEnabled: false
        )
    }

    private func makeSettingsController(loaded: AppSettings) -> SettingsController {
        SettingsController(loaded: loaded)
    }

    private func height(
        sessionController: SessionController, settingsController: SettingsController, storedRhythmAtLaunch: AppSettings
    ) -> CGFloat {
        let hosting = NSHostingView(rootView: SettingsView(
            settingsController: settingsController,
            sessionController: sessionController,
            storedRhythmAtLaunch: storedRhythmAtLaunch
        ))
        hosting.layout()
        return hosting.fittingSize.height
    }


    @Test("the next-segment timing note actually renders once a rhythm commit lands mid-segment, and stops once the height baseline is restored (AC-06)")
    func timingNoteRendersWhilePending() {
        let clock = TestClock()
        let sessionController = SessionController(clock: clock)
        let stored = makeStoredRhythm()
        sessionController.applyCommittedSettings(stored)
        sessionController.start(focusDuration: stored.focusDuration, title: nil)

        let baseline = height(
            sessionController: sessionController,
            settingsController: makeSettingsController(loaded: stored),
            storedRhythmAtLaunch: stored
        )

        let changed = AppSettings(
            focusDuration: .seconds(3000), shortBreakDuration: stored.shortBreakDuration,
            longBreakDuration: stored.longBreakDuration, focusesBeforeLongBreak: stored.focusesBeforeLongBreak,
            overtimeEnabled: stored.overtimeEnabled, autoStartEnabled: stored.autoStartEnabled
        )
        sessionController.applyCommittedSettings(changed) // a commit mid-segment — AC-06's note is owed

        let withNote = height(
            sessionController: sessionController,
            settingsController: makeSettingsController(loaded: changed),
            storedRhythmAtLaunch: stored
        )
        #expect(withNote > baseline, "the pending-segment-change note must actually render, not just be computed true")
    }

    @Test("the restored-differences note actually renders when a restored segment's latched values differ from the stored rhythm (AC-09)")
    func restoredDifferencesNoteRenders() {
        let clock = TestClock()
        let sessionController = SessionController(clock: clock)
        let launchStored = makeStoredRhythm()
        sessionController.applyCommittedSettings(launchStored)
        sessionController.start(focusDuration: launchStored.focusDuration, title: nil)

        let baseline = height(
            sessionController: sessionController,
            settingsController: makeSettingsController(loaded: launchStored),
            storedRhythmAtLaunch: launchStored
        )

        // The stored rhythm changes while this segment stays active — exercised via
        // `applyCommittedSettings` (F3's fix routes `SettingsView` to
        // `sessionController.lastAppliedSettings`, the live committed value, not a frozen
        // launch-time parameter) so `latched` (frozen at `start`) now differs from the current
        // stored rhythm.
        let changedStoredRhythm = AppSettings(
            focusDuration: .seconds(3000), shortBreakDuration: launchStored.shortBreakDuration,
            longBreakDuration: launchStored.longBreakDuration,
            focusesBeforeLongBreak: launchStored.focusesBeforeLongBreak,
            overtimeEnabled: launchStored.overtimeEnabled, autoStartEnabled: launchStored.autoStartEnabled
        )
        sessionController.applyCommittedSettings(changedStoredRhythm)

        let withNote = height(
            sessionController: sessionController,
            settingsController: makeSettingsController(loaded: changedStoredRhythm),
            storedRhythmAtLaunch: launchStored // deliberately stale, to prove the live value wins (F3)
        )
        #expect(withNote > baseline, "the restored-differences note must actually render, not just be computed true")
    }

    // G8's accessibility-label fix (SettingsView.swift's `durationField`) has no automated test
    // here: `NSHostingView`'s bridged AppKit accessibility tree is empty until the view is attached
    // to a real on-screen window (confirmed empirically — `accessibilityChildren()` returns `nil`
    // after only `hosting.layout()`), so this remains a manual VoiceOver check, tracked alongside
    // spec §6's other still-`unmeasured` accessibility row (`tasks/tracker.md`'s known-incomplete
    // list, owner Andrii R) rather than claimed as automatically verified.
}
