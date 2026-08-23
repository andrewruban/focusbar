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

    @Test("a freshly-constructed model's fields show the loaded rhythm, not a blank form (AC-02, review round 4, F9)")
    func freshModelSeedsAllFourFieldsFromTheLoadedRhythm() {
        let controller = makeController(
            focusDuration: .seconds(3000), shortBreakDuration: .seconds(600),
            longBreakDuration: .seconds(1800), focusesBeforeLongBreak: 3
        )
        let model = SettingsFormModel(controller: controller)

        #expect(model.focusText == "50", "the restored rhythm must be offered back with no re-entry required")
        #expect(model.shortBreakText == "10")
        #expect(model.longBreakText == "30")
        #expect(model.thresholdText == "3")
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


    /// Every test below drives EXACTLY ONE of the three notes true and leaves the other two false
    /// (review round 3, H7/H9): the round-2 suite drove a single scenario that made
    /// `hasPendingSegmentRhythmChange` and `restoredValuesDiffering` true SIMULTANEOUSLY and
    /// asserted only `withNote > baseline`, so deleting EITHER note's `Text` from `body` still left
    /// the OTHER note's height increase intact — mutation-verified: both `timingNotes` and
    /// `restoredDifferencesNote` could be deleted from `SettingsView.body` with the whole app
    /// bundle green. Isolating the precondition per test means deleting the one note under test is
    /// the ONLY way to make ITS test pass while the others still fail, so no single deletion can
    /// hide behind an unrelated note that happens to share the same scenario.
    ///
    /// `NSHostingView`'s bridged AppKit accessibility tree is empty until the view is attached to a
    /// real on-screen window (confirmed empirically — `accessibilityChildren()` returns `nil` after
    /// only `hosting.layout()`), so height (not extracted text) remains the discriminating signal;
    /// isolating the precondition is what makes that signal trustworthy again.
    private func noNotesBaseline() -> (sessionController: SessionController, stored: AppSettings, height: CGFloat) {
        let clock = TestClock()
        let sessionController = SessionController(clock: clock)
        let stored = makeStoredRhythm()
        sessionController.applyCommittedSettings(stored, isLaunchSeed: true)
        sessionController.start(focusDuration: stored.focusDuration, title: nil)
        let baseline = height(
            sessionController: sessionController,
            settingsController: makeSettingsController(loaded: stored),
            storedRhythmAtLaunch: stored
        )
        return (sessionController, stored, baseline)
    }

    @Test("the next-segment note renders for a staged (uncommitted) edit alone — auto-start and restored-diff both stay silent (AC-06, review round 3, H5/H7)")
    func nextSegmentNoteRendersAloneForAStagedEdit() {
        let (sessionController, stored, baseline) = noNotesBaseline()

        // A staged edit in a FRESH settings window, never committed — H5's live-preview path.
        let settingsController = makeSettingsController(loaded: stored)
        settingsController.setShortBreakDuration(.seconds(120))

        let withNote = height(
            sessionController: sessionController, settingsController: settingsController, storedRhythmAtLaunch: stored
        )
        #expect(withNote > baseline, "the staged edit must render the next-segment note live, before the window ever closes")
        #expect(!sessionController.hasPendingAutoStartChange(against: settingsController.stagedSettings.autoStartEnabled), "auto-start was never touched")
        #expect(
            sessionController.restoredValuesDiffering(fromStoredRhythm: sessionController.lastAppliedSettings ?? stored).isEmpty,
            "nothing was restored across a rhythm change in this scenario"
        )
    }

    @Test("the next-boundary note renders for a staged (uncommitted) auto-start toggle alone — the segment-rhythm note stays silent (AC-07, review round 3, H5/H7)")
    func nextBoundaryNoteRendersAloneForAStagedToggle() {
        let (sessionController, stored, baseline) = noNotesBaseline()

        let settingsController = makeSettingsController(loaded: stored)
        settingsController.setAutoStartEnabled(!stored.autoStartEnabled)

        let withNote = height(
            sessionController: sessionController, settingsController: settingsController, storedRhythmAtLaunch: stored
        )
        #expect(withNote > baseline, "the staged toggle must render the next-boundary note live, before the window ever closes")
        #expect(!sessionController.hasPendingSegmentRhythmChange(against: settingsController.stagedSettings), "no rhythm field was touched, only auto-start")
    }

    @Test("the restored-differences note renders alone when a restored segment differs from the CURRENT stored rhythm, with no edit staged (AC-09, review round 3, H7)")
    func restoredDifferencesNoteRendersAloneWithNoStagedEdit() {
        let launchStored = makeStoredRhythm()
        let changedStoredRhythm = AppSettings(
            focusDuration: .seconds(3000), shortBreakDuration: launchStored.shortBreakDuration,
            longBreakDuration: launchStored.longBreakDuration,
            focusesBeforeLongBreak: launchStored.focusesBeforeLongBreak,
            overtimeEnabled: launchStored.overtimeEnabled, autoStartEnabled: launchStored.autoStartEnabled
        )

        // Baseline: an otherwise-identical session where the stored rhythm never changed —
        // measured on its OWN controller, before the other one commits the change, so the two
        // renders differ ONLY in whether a restore-across-a-rhythm-change happened.
        let baselineController = SessionController(clock: TestClock())
        baselineController.applyCommittedSettings(launchStored, isLaunchSeed: true)
        baselineController.start(focusDuration: launchStored.focusDuration, title: nil)
        let baseline = height(
            sessionController: baselineController,
            settingsController: makeSettingsController(loaded: launchStored),
            storedRhythmAtLaunch: launchStored
        )

        // The stored rhythm changed while this segment stayed active — restored as a launch SEED,
        // never a live edit, exactly as it would across an actual quit/reopen (review round 2, G3).
        let sessionController = SessionController(clock: TestClock())
        sessionController.applyCommittedSettings(launchStored, isLaunchSeed: true)
        sessionController.start(focusDuration: launchStored.focusDuration, title: nil)
        sessionController.applyCommittedSettings(changedStoredRhythm, isLaunchSeed: true)

        // A fresh settings window, loaded straight from the current stored rhythm — NO staged edit.
        let withNote = height(
            sessionController: sessionController,
            settingsController: makeSettingsController(loaded: changedStoredRhythm),
            storedRhythmAtLaunch: launchStored
        )
        #expect(withNote > baseline, "the restored-differences note must render even with nothing staged this window")
        #expect(!sessionController.hasPendingSegmentRhythmChange, "no live commit has happened this run — the segment-rhythm note must stay silent")
        #expect(!sessionController.hasPendingSegmentRhythmChange(against: changedStoredRhythm), "an unedited fresh load must not itself preview the segment-rhythm note")
    }

    /// Structural, not height-based (review round 3, H9): `body`'s static return type is a
    /// compile-time-resolved concrete type (SwiftUI opaque `some View` results get inlined into
    /// the caller's type), so deleting a whole row from `SettingsView.body` changes the STRING
    /// description of `type(of: view.body)` itself — no rendering, no window, no height
    /// measurement, and no flakiness against font-metric changes. Verified empirically: printing
    /// this type shows `ForEach<Array<RhythmPreset>, ...>` exactly where `presetPicker` sits in the
    /// `VStack`'s `TupleView`, and `RoundedBorderTextFieldStyle` once per duration field.
    @Test("the preset picker and all four duration fields are compiled into the view body — deleting any one changes its own concrete type (review round 3, H9)")
    func presetPickerAndFieldsAreStructurallyPresent() {
        let stored = makeStoredRhythm()
        let sessionController = SessionController(clock: TestClock())
        let view = SettingsView(
            settingsController: makeSettingsController(loaded: stored), sessionController: sessionController, storedRhythmAtLaunch: stored
        )
        let bodyType = String(reflecting: type(of: view.body))

        #expect(bodyType.contains("RhythmPreset"), "the preset picker's ForEach<RhythmPreset> must be compiled into the view body")
        #expect(
            bodyType.components(separatedBy: "RoundedBorderTextFieldStyle").count - 1 == 4,
            "exactly four duration fields (focus, short break, long break, threshold) must be compiled into the view body"
        )
        #expect(
            bodyType.components(separatedBy: "SwiftUI.Toggle<SwiftUI.Text>").count - 1 == 2,
            "exactly two toggles (overtime, auto-start) must be compiled into the view body"
        )
    }

    @Test("an invalid duration renders the inline error text, growing the view versus a valid commit (AC-03, review round 3, H9)")
    func inlineErrorRendersOnInvalidCommit() {
        // No active segment — none of the three timing/diff notes can fire regardless of what
        // gets staged or committed, isolating this test to the inline error alone.
        let sessionController = SessionController(clock: TestClock())
        let stored = makeStoredRhythm()

        let validModel = SettingsFormModel(controller: makeSettingsController(loaded: stored))
        validModel.focusText = "10"
        validModel.commitFocusText()
        #expect(validModel.focusError == nil)
        let hostingValid = NSHostingView(rootView: SettingsView(
            model: validModel, sessionController: sessionController, storedRhythmAtLaunch: stored
        ))
        hostingValid.layout()
        let validHeight = hostingValid.fittingSize.height

        let invalidModel = SettingsFormModel(controller: makeSettingsController(loaded: stored))
        invalidModel.focusText = "-5"
        invalidModel.commitFocusText()
        #expect(invalidModel.focusError != nil, "the model itself must have refused the value")
        let hostingInvalid = NSHostingView(rootView: SettingsView(
            model: invalidModel, sessionController: sessionController, storedRhythmAtLaunch: stored
        ))
        hostingInvalid.layout()
        let invalidHeight = hostingInvalid.fittingSize.height

        #expect(invalidHeight > validHeight, "the inline error text must actually render and add height versus the valid case")
    }

    @Test("a sub-1 threshold renders its own inline error text, growing the view versus a valid commit (AC-04, review round 4, F17)")
    func thresholdErrorRendersOnInvalidCommit() {
        // `inlineErrorRendersOnInvalidCommit` above proves AC-03's DURATION field error renders;
        // this is the separate AC-04 THRESHOLD field, which test-plan.md claimed "component"
        // coverage for with no such test actually existing.
        let sessionController = SessionController(clock: TestClock())
        let stored = makeStoredRhythm()

        let validModel = SettingsFormModel(controller: makeSettingsController(loaded: stored))
        let hostingValid = NSHostingView(rootView: SettingsView(
            model: validModel, sessionController: sessionController, storedRhythmAtLaunch: stored
        ))
        hostingValid.layout()
        let validHeight = hostingValid.fittingSize.height

        let invalidModel = SettingsFormModel(controller: makeSettingsController(loaded: stored))
        invalidModel.thresholdText = "0"
        invalidModel.commitThresholdText()
        #expect(invalidModel.thresholdError != nil, "the model itself must have refused the value")
        let hostingInvalid = NSHostingView(rootView: SettingsView(
            model: invalidModel, sessionController: sessionController, storedRhythmAtLaunch: stored
        ))
        hostingInvalid.layout()
        let invalidHeight = hostingInvalid.fittingSize.height

        #expect(invalidHeight > validHeight, "the threshold's inline error text must actually render and add height versus the valid case")
    }


    @Test("a pending settings-write-failure notice renders inside the settings window itself (AC-10, review round 3, H15)")
    func settingsWriteFailureNoticeRendersInline() async throws {
        let stored = makeStoredRhythm()
        let settingsStore = SpySettingsStoring()
        await settingsStore.setShouldThrowOnWrite(true)
        let coordinator = SessionPersistenceCoordinator(store: SpySessionStoring(), settingsStore: settingsStore)
        await coordinator.commitSettings(stored) // forces .settingsWriteFailure to become pending
        #expect(coordinator.pendingNotice == .settingsWriteFailure)

        let sessionController = SessionController(clock: TestClock())
        let baseline = height(
            sessionController: sessionController, settingsController: makeSettingsController(loaded: stored), storedRhythmAtLaunch: stored
        )

        let hosting = NSHostingView(rootView: SettingsView(
            settingsController: makeSettingsController(loaded: stored), sessionController: sessionController,
            storedRhythmAtLaunch: stored, persistence: coordinator
        ))
        hosting.layout()
        let withNotice = hosting.fittingSize.height

        #expect(withNotice > baseline, "the settings-write-failure notice must render inside the settings window itself, not only in the popover")
    }

    @Test("a session-scoped notice does NOT render inside the settings window — that belongs on the popover (review round 4, F15)")
    func sessionScopedNoticeDoesNotRenderInSettingsWindow() async throws {
        let stored = makeStoredRhythm()
        let coordinator = SessionPersistenceCoordinator(store: SpySessionStoring())
        coordinator.markStoreNotDurable() // forces .historyUnavailable to become pending
        await coordinator.refreshPendingNotice()
        #expect(coordinator.pendingNotice == .historyUnavailable)

        let sessionController = SessionController(clock: TestClock())
        let baseline = height(
            sessionController: sessionController, settingsController: makeSettingsController(loaded: stored), storedRhythmAtLaunch: stored
        )

        let hosting = NSHostingView(rootView: SettingsView(
            settingsController: makeSettingsController(loaded: stored), sessionController: sessionController,
            storedRhythmAtLaunch: stored, persistence: coordinator
        ))
        hosting.layout()
        let withPendingNotice = hosting.fittingSize.height

        #expect(
            withPendingNotice == baseline,
            "a session-scoped notice (.historyUnavailable) is about a surface this window has nothing to do with — it must not render here"
        )
    }

    // G8's accessibility-label fix (SettingsView.swift's `durationField`) has no automated test
    // here: `NSHostingView`'s bridged AppKit accessibility tree is empty until the view is attached
    // to a real on-screen window (confirmed empirically — `accessibilityChildren()` returns `nil`
    // after only `hosting.layout()`), so this remains a manual VoiceOver check, tracked alongside
    // spec §6's other still-`unmeasured` accessibility row (`tasks/tracker.md`'s known-incomplete
    // list, owner Andrii R) rather than claimed as automatically verified.
}
