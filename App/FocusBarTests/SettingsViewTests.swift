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

    @Test("a fractional-minute stored duration round-trips through the displayed text unchanged (AC-02/AC-03, round 6, RD6-10)")
    func fractionalMinutesRoundTripThroughDisplayedText() {
        let controller = makeController(focusDuration: .seconds(1530)) // 25.5 minutes
        let model = SettingsFormModel(controller: controller)

        #expect(model.focusText == "25.50", "a fractional-minute duration must be shown with its fraction, not truncated to a whole number")

        model.commitFocusText()
        #expect(
            controller.focusDuration == .seconds(1530),
            "committing the displayed text back must reproduce the exact stored duration, not a rounded one"
        )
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

    @Test("a threshold accepted via R10-1's widened non-Int-parseable spelling resyncs the field to the accepted VALUE, not the raw typed text (review round 11, R11-12)")
    func acceptedThresholdResyncsFieldToTheCommittedValue() {
        let controller = makeController()
        let model = SettingsFormModel(controller: controller)

        model.thresholdText = "1e3"
        model.commitThresholdText()

        #expect(model.thresholdError == nil)
        #expect(controller.focusesBeforeLongBreak == 1000)
        #expect(
            model.thresholdText == "1000",
            "the field must show what was actually staged (1000), not the raw spelling the Engineer typed (\"1e3\") — the two diverging is invisible to the Engineer until they look away and back"
        )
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

    @Test("the notes state their own actual timing in plain language, not just distinct placeholder strings (review round 7, R7-12)")
    func notesStateTheirOwnTiming() {
        // `notesAreDistinct` above only proves the two constants differ — emptying both to "" and
        // "x" would still pass it. AC-06 promises "the change is stated as applying from the next
        // segment"; AC-07 promises the settings window "describes that timing distinctly rather
        // than repeating the next-segment wording."
        #expect(!SettingsTimingNoteFormatter.nextSegmentNote.isEmpty)
        #expect(SettingsTimingNoteFormatter.nextSegmentNote.localizedCaseInsensitiveContains("next"))
        #expect(!SettingsTimingNoteFormatter.nextBoundaryNote.isEmpty)
        #expect(
            SettingsTimingNoteFormatter.nextBoundaryNote.localizedCaseInsensitiveContains("carries itself")
                || SettingsTimingNoteFormatter.nextBoundaryNote.localizedCaseInsensitiveContains("following segment"),
            "AC-07: must name the actual timing (the current session next carrying itself into the following segment), not just any non-empty string — mutation-proven (review round 8, R8-12): blanking the constant to a placeholder previously left the whole gate green"
        )
        #expect(
            !SettingsTimingNoteFormatter.nextBoundaryNote.localizedCaseInsensitiveContains("next focus or break"),
            "AC-07: must not repeat AC-06's next-segment wording verbatim"
        )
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

    @Test("each field's display name states the actual field it names, not a placeholder string (review round 9, R9-7 — only .focusDuration had a content assertion; the other four were placeholder-reducible with the gate green)")
    func eachDisplayNameStatesItsOwnField() {
        #expect(RestoredRhythmField.focusDuration.displayName == "focus length")
        #expect(RestoredRhythmField.shortBreakDuration.displayName == "short break")
        #expect(RestoredRhythmField.longBreakDuration.displayName == "long break")
        #expect(RestoredRhythmField.focusesBeforeLongBreak.displayName == "focuses before a long break")
        #expect(RestoredRhythmField.overtimeEnabled.displayName == "overtime")
    }
}

/// T13 — instantiates the REAL `SettingsView`, not just its view-model (`SettingsFormModel`
/// above). Before this suite, `SettingsView` itself was rendered by zero tests — including
/// `SettingsWindowControllerTests`, which at the time hosted only `AnyView(EmptyView())` — so the
/// pending-note / restored-diff wiring inside `SettingsView.body` could regress with the whole
/// gate green (review 2026-08-22, F7; this is what let F2's staleness bug through undetected).
/// `SettingsWindowControllerTests` has since hosted the REAL `SettingsView` in several of its own
/// cases too (review round 3, H13) — corrected present-tense claim, review round 17, stage-2.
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

    /// `height`'s sibling (review round 12, R12-4): neither `timingNoteTexts` nor
    /// `restoredDifferencesText` had ever had their RENDERED wording checked against what they
    /// actually compute — only that SOME text renders (via `height`) and that the property itself
    /// computes the right string in isolation (never observing `body`'s own `Text(...)` argument).
    /// `SettingsView`'s VStack imposes no `.frame(width:)` of its own, and the two field-row
    /// elements that DO have a fixed width (`durationField`'s 80pt `TextField`, the toggles) never
    /// vary — so, exactly as `NoticeBannerView`'s width already proved per notice kind, a note row
    /// whose own text is the widest content in the form drives the WHOLE hosted view's fitting
    /// width. Two different note strings (or two different sets of restored-differing field names)
    /// must therefore lay out to two different widths if `body` genuinely renders each one's own
    /// text — a single shared placeholder for both would collapse them to the same width.
    private func width(
        sessionController: SessionController, settingsController: SettingsController, storedRhythmAtLaunch: AppSettings
    ) -> CGFloat {
        let hosting = NSHostingView(rootView: SettingsView(
            settingsController: settingsController,
            sessionController: sessionController,
            storedRhythmAtLaunch: storedRhythmAtLaunch
        ))
        hosting.layout()
        return hosting.fittingSize.width
    }

    /// `width`'s sibling for the case width itself cannot discriminate (review round 13, R13-6):
    /// `nextSegmentNote` (49 chars) is narrower than the form's OTHER content, so it never becomes
    /// the widest row and never moves `fittingSize.width` — measured, blanking JUST that note left
    /// the unconstrained width unchanged from baseline. Constraining the hosted view to a width
    /// narrower than its own natural content (220pt, chosen empirically: comfortably forces BOTH
    /// notes to wrap while still fitting the field rows) makes the NOTE's own text the thing that
    /// determines how many lines it wraps to, and therefore the view's HEIGHT — independent of
    /// what else in the form happens to be wider when unconstrained.
    private func wrappedHeight(
        sessionController: SessionController, settingsController: SettingsController, storedRhythmAtLaunch: AppSettings
    ) -> CGFloat {
        let hosting = NSHostingView(rootView: SettingsView(
            settingsController: settingsController,
            sessionController: sessionController,
            storedRhythmAtLaunch: storedRhythmAtLaunch
        ).frame(width: 220))
        hosting.layout()
        return hosting.fittingSize.height
    }


    /// Every test below drives EXACTLY ONE of the three notes true and leaves the other two false
    /// (review round 3, H7/H9): the round-2 suite drove a single scenario that made
    /// `hasPendingSegmentRhythmChange` and `restoredValuesDiffering` true SIMULTANEOUSLY and
    /// asserted only `withNote > baseline`, so deleting EITHER note's `Text` from `body` still left
    /// the OTHER note's height increase intact — mutation-verified: both `timingNoteTexts` and
    /// `restoredDifferencesText` could be deleted from `SettingsView.body` with the whole app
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

    @Test("the next-segment and next-boundary notes render their OWN distinct wording — not one shared placeholder for both (AC-06/AC-07, review round 12, R12-4; round 13, R13-6)")
    func timingNotesRenderTheirOwnDistinctWidths() {
        // Both scenarios start from a rhythm that ALREADY matches no preset — "Custom" — so
        // `activeRhythmLabel` reads identically in both and cannot itself shift the measured
        // width. (First attempt at this test started both from `makeStoredRhythm()`, which matches
        // `.classic` exactly: staging a duration edit to trigger `nextSegmentNote` flips the label
        // to "Custom" while the auto-start-only edit for `nextBoundaryNote` leaves it "Classic" —
        // two DIFFERENT confounding labels, not the note text, were what the widths actually
        // differed on; mutation-verified the hard way, by watching this test survive both note
        // `Text`s being blanked to `"x"`.)
        let customStored = AppSettings(
            focusDuration: .seconds(1234), shortBreakDuration: .seconds(321),
            longBreakDuration: .seconds(999), focusesBeforeLongBreak: 5,
            overtimeEnabled: true, autoStartEnabled: false
        )

        let segmentController = SessionController(clock: TestClock())
        segmentController.applyCommittedSettings(customStored, isLaunchSeed: true)
        segmentController.start(focusDuration: customStored.focusDuration, title: nil)
        let segmentSettingsController = makeSettingsController(loaded: customStored)
        segmentSettingsController.setShortBreakDuration(.seconds(120))
        let segmentWidth = width(
            sessionController: segmentController, settingsController: segmentSettingsController, storedRhythmAtLaunch: customStored
        )

        let boundaryController = SessionController(clock: TestClock())
        boundaryController.applyCommittedSettings(customStored, isLaunchSeed: true)
        boundaryController.start(focusDuration: customStored.focusDuration, title: nil)
        let boundarySettingsController = makeSettingsController(loaded: customStored)
        boundarySettingsController.setAutoStartEnabled(!customStored.autoStartEnabled)
        let boundaryWidth = width(
            sessionController: boundaryController, settingsController: boundarySettingsController, storedRhythmAtLaunch: customStored
        )

        #expect(
            segmentSettingsController.activeRhythm == boundarySettingsController.activeRhythm,
            "sanity: both scenarios must show the SAME active-rhythm label (\"Custom\") so it cannot be the thing the widths below differ on"
        )
        #expect(
            segmentWidth != boundaryWidth,
            "SettingsTimingNoteFormatter.nextSegmentNote (\(SettingsTimingNoteFormatter.nextSegmentNote.count) chars) and .nextBoundaryNote (\(SettingsTimingNoteFormatter.nextBoundaryNote.count) chars) are very different lengths — body rendering a single shared placeholder for both (round 11's own undetected mutation) would collapse these to the same width"
        )

        // The unconstrained WIDTH comparison above only proves `nextBoundaryNote` (91 chars)
        // renders something — `nextSegmentNote` (49 chars) is narrower than the form's OTHER
        // content, so it never becomes the widest row and never moves `fittingSize.width` at all;
        // measured, blanking JUST that note left the unconstrained width unchanged from baseline
        // (review round 13, R13-6). A width-CONSTRAINED (wrapped) height comparison against a
        // same-rhythm, no-note baseline closes that: forcing wrap makes the note's OWN text length
        // the thing that determines how many lines it takes, independent of what else is wider.
        let baselineController = SessionController(clock: TestClock())
        baselineController.applyCommittedSettings(customStored, isLaunchSeed: true)
        baselineController.start(focusDuration: customStored.focusDuration, title: nil)
        let baselineWrappedHeight = wrappedHeight(
            sessionController: baselineController,
            settingsController: makeSettingsController(loaded: customStored),
            storedRhythmAtLaunch: customStored
        )
        let segmentWrappedHeight = wrappedHeight(
            sessionController: segmentController, settingsController: segmentSettingsController, storedRhythmAtLaunch: customStored
        )
        // `!=` alone is not enough (measured, and mutation-confirmed): ANY non-empty row —
        // including a one-character placeholder, or even `Text("")`, which SwiftUI still reserves
        // a line's height for — adds SOME height over a zero-row baseline, so a mutation swapping
        // `nextSegmentNote`'s real text for a short placeholder still satisfies `!=` and slipped
        // through undetected. The real 49-char string genuinely wraps to TWO lines at this width;
        // a one-line placeholder (including a truly blank string) does not. `wrapThreshold` below
        // is not a synthetic isolated-line estimate — an isolated `VStack{ Text("x") }` measured
        // 13.0pt of marginal cost here, but a genuinely BLANK row measured inside the real form
        // (review round 13, R13-6's own mutation test) cost 22.0pt, not 13.0pt — some interaction
        // with this VStack's other rows means an isolated reference does not transfer. The
        // threshold is instead pinned directly between the two REAL, measured deltas at this exact
        // scenario/width: the true two-line render costs 34.0pt over baseline; the undetected
        // mutation (a blank row in the same position) cost 22.0pt. 28.0 sits with a comfortable
        // margin on both sides of that measured gap.
        let wrapThreshold: CGFloat = 28.0
        #expect(
            segmentWrappedHeight - baselineWrappedHeight > wrapThreshold,
            "nextSegmentNote must WRAP TO MORE THAN ONE LINE at this width, past its own no-note baseline (measured: the real two-line render costs 34.0pt; a blanked-out placeholder for JUST this note — round 13's own undetected mutation — costs only 22.0pt, which is what let it survive the previous `!=` comparison)"
        )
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

    @Test("restoredDifferencesText renders the ACTUAL field names that differ — one differing field's note is narrower than three's, not one shared placeholder for both (AC-09, review round 12, R12-4)")
    func restoredDifferencesNoteRendersItsOwnFieldNames() {
        func widthWithDiffering(_ changed: (AppSettings) -> AppSettings) -> CGFloat {
            let launchStored = makeStoredRhythm()
            let changedStoredRhythm = changed(launchStored)
            let sessionController = SessionController(clock: TestClock())
            sessionController.applyCommittedSettings(launchStored, isLaunchSeed: true)
            sessionController.start(focusDuration: launchStored.focusDuration, title: nil)
            sessionController.applyCommittedSettings(changedStoredRhythm, isLaunchSeed: true)
            return width(
                sessionController: sessionController,
                settingsController: makeSettingsController(loaded: changedStoredRhythm),
                storedRhythmAtLaunch: launchStored
            )
        }

        // ONE field differs — "focus length".
        let oneFieldWidth = widthWithDiffering { stored in
            AppSettings(
                focusDuration: .seconds(3000), shortBreakDuration: stored.shortBreakDuration,
                longBreakDuration: stored.longBreakDuration, focusesBeforeLongBreak: stored.focusesBeforeLongBreak,
                overtimeEnabled: stored.overtimeEnabled, autoStartEnabled: stored.autoStartEnabled
            )
        }
        // THREE fields differ — "focus length, short break, long break".
        let threeFieldsWidth = widthWithDiffering { stored in
            AppSettings(
                focusDuration: .seconds(3000), shortBreakDuration: .seconds(120),
                longBreakDuration: .seconds(1200), focusesBeforeLongBreak: stored.focusesBeforeLongBreak,
                overtimeEnabled: stored.overtimeEnabled, autoStartEnabled: stored.autoStartEnabled
            )
        }

        #expect(
            oneFieldWidth != threeFieldsWidth,
            "a comma-joined list of three field names is longer than one — body rendering a fixed placeholder regardless of WHICH or HOW MANY fields differ would collapse these to the same width"
        )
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

    @Test("presetAction(_:) — the EXACT closure the rendered preset Button carries — actually selects the preset on the model (AC-01/AC-05, review round 5, NEW-1a)")
    func presetActionSelectsThePreset() {
        let stored = makeStoredRhythm()
        let sessionController = SessionController(clock: TestClock())
        let settingsController = makeSettingsController(loaded: stored)
        let sut = SettingsView(
            settingsController: settingsController, sessionController: sessionController, storedRhythmAtLaunch: stored
        )

        sut.presetAction(.sprint)()

        #expect(settingsController.focusDuration == RhythmPreset.sprint.focusDuration)
        #expect(sut.activeRhythmLabel == "Sprint")
    }

    @Test("activeRhythmLabel renders the actual selected preset's name, or \"Custom\" — not merely SOME string (AC-01/AC-05, review round 5, NEW-1a)")
    func activeRhythmLabelRendersTheRealName() {
        let stored = makeStoredRhythm()
        let sessionController = SessionController(clock: TestClock())
        let settingsController = makeSettingsController(loaded: stored)
        let sut = SettingsView(
            settingsController: settingsController, sessionController: sessionController, storedRhythmAtLaunch: stored
        )

        settingsController.selectPreset(.classic)
        #expect(sut.activeRhythmLabel == "Classic")

        settingsController.setFocusDuration(.seconds(1))
        #expect(sut.activeRhythmLabel == "Custom", "an edited field must fall through to Custom, never keep reporting the last preset's name")

        // Deep Work is the third named preset — Sprint and Classic are pinned above, but the
        // default preset's own name had no equivalent assertion anywhere (review round 9, R9-8).
        settingsController.selectPreset(.deepWork)
        #expect(sut.activeRhythmLabel == "Deep Work")
    }

    /// The test above only proves `activeRhythmLabel` COMPUTES the right string — never that
    /// `presetPicker`'s own `Text(activeRhythmLabel)` render call site actually uses it, the same
    /// gap R13-5/R13-6 closed for the notice banner and the timing notes. `test-plan.md`'s AC-05
    /// row (review round 6, RD6-D) called a render-site check for this "not achievable here",
    /// reasoning that `.bordered`-style `Button`s don't materialize as introspectable AppKit
    /// controls in this headless host — true of the PRESET BUTTONS, but not of this `Text`.
    ///
    /// Originally closed (round 13, R13-9) via UNCONSTRAINED width, the same technique
    /// `NoticeBannerView` and the timing notes use — but round 14's `.borderless` preset-button
    /// style change (R14-4) narrowed `presetPicker`'s own row enough that it stopped being the
    /// form's widest row, collapsing `deepWorkWidth`/`customWidth` to the same value (measured:
    /// both 273.0) and silently defeating that version of this test. Rewritten (R14-5) using the
    /// SAME width-constrained wrap-detection technique R13-6 established, at a single hardcoded
    /// 240pt frame — "Deep Work" (9 chars) wraps `presetPicker`'s row to an extra line that
    /// "Custom" (6 chars) does not, making HEIGHT the discriminating signal instead of WIDTH.
    ///
    /// That single hardcoded width was itself fragile (review round 15, test-adequacy, measured by
    /// sweeping 200–320pt in 5pt steps): the discriminating band is only ~225–245pt, NARROWER than
    /// R14-5's own doc claimed ("every width from 260pt up converges" understated where
    /// convergence actually starts), and the SIGN of the difference flips partway through that
    /// band (225/230: deepWork &lt; custom; 235/240/245: deepWork &gt; custom) — a routine ~10pt
    /// shift in the form's intrinsic width (a preset rename, a caption-font change, a spacing
    /// tweak) would false-fail a test pinned to one point inside it. Rewritten again (round 15) to
    /// scan a range and count how many sampled widths discriminate, rather than asserting ONE
    /// specific width does — survives the band shifting by a few points, and doesn't care about
    /// the sign flip since it only checks inequality.
    ///
    /// Step tightened `5` → `1` (round 16, test-adequacy): at `by: 5`, the ~20pt band only ever
    /// yields ~5 discriminating samples against a `>= 3` threshold — robust to the band SHIFTING,
    /// but not to it NARROWING by ~15pt, which would already drop below 3. At `by: 1` the same
    /// band yields roughly 20 samples, giving the same `>= 3` threshold a genuine order-of-magnitude
    /// margin, at negligible added cost (140 renders instead of 29; the whole test still runs in
    /// well under a second).
    @Test("the preset picker's active-rhythm label renders at its OWN render site, not a placeholder — real hosted heights differ between \"Deep Work\" and \"Custom\" at MULTIPLE widths narrow enough to force a wrap (AC-01/AC-05, review round 13 R13-9; round 14 R14-5; round 15)")
    func activeRhythmLabelRendersAtItsOwnRenderSite() {
        let stored = makeStoredRhythm()
        let sessionController = SessionController(clock: TestClock())

        let deepWorkSettingsController = makeSettingsController(loaded: stored)
        deepWorkSettingsController.selectPreset(.deepWork)
        let customSettingsController = makeSettingsController(loaded: stored)
        customSettingsController.selectPreset(.deepWork)
        customSettingsController.setFocusDuration(.seconds(1))

        func wrappedHeight(_ settingsController: SettingsController, width: CGFloat) -> CGFloat {
            let hosting = NSHostingView(rootView: SettingsView(
                settingsController: settingsController, sessionController: sessionController, storedRhythmAtLaunch: stored
            ).frame(width: width))
            hosting.layout()
            return hosting.fittingSize.height
        }
        let discriminatingWidths = stride(from: CGFloat(180), through: 320, by: 1).filter { width in
            wrappedHeight(deepWorkSettingsController, width: width) != wrappedHeight(customSettingsController, width: width)
        }

        #expect(
            discriminatingWidths.count >= 3,
            "\"Deep Work\" and \"Custom\" are different lengths — body rendering a placeholder for activeRhythmLabel at its render site (rather than genuinely binding to the property) would collapse these to the same wrapped height at every scanned width, not just most of them; found \(discriminatingWidths.count) discriminating widths out of 141 sampled"
        )
    }

    @Test("the four rhythm field labels/constants each state their own field, not a swappable neighbor's (review round 11, R11-4 — the threshold label was assertable by a check equally true of the long-break label, so swapping the two passed)")
    func labelConstantsAreNotInterchangeable() {
        #expect(SettingsView.headingText == "Settings")
        #expect(SettingsView.focusFieldLabel.localizedCaseInsensitiveContains("focus"))
        #expect(SettingsView.shortBreakFieldLabel.localizedCaseInsensitiveContains("short break"))
        #expect(SettingsView.longBreakFieldLabel.localizedCaseInsensitiveContains("long break"))
        #expect(!SettingsView.longBreakFieldLabel.localizedCaseInsensitiveContains("focuses"))
        #expect(SettingsView.thresholdFieldLabel.localizedCaseInsensitiveContains("focuses"))
        #expect(!SettingsView.thresholdFieldLabel.localizedCaseInsensitiveContains("long break (minutes)"))
        #expect(SettingsView.overtimeToggleLabel.localizedCaseInsensitiveContains("overtime"))
        #expect(SettingsView.autoStartToggleLabel.localizedCaseInsensitiveContains("auto-start"))
    }

    /// Closes stage-1 traceability's render-site gap for AC-01/AC-05 (review round 14, R14-4;
    /// parameterized round 15 over all three buttons — stage-1, stage-2, AND test-adequacy each
    /// independently found round 14's version proved only the FIRST button):
    /// `presetActionSelectsThePreset` above drives `sut.presetAction(.sprint)()` directly — proving
    /// the closure works, never that `body`'s `Button(preset.displayName, action:
    /// presetAction(preset))` still hands it to the RENDERED button at THAT position. Round 14's
    /// version clicked only `buttons.first` (Deep Work) — mutation-proven, `presetAction(.deepWork)`
    /// hardcoded for EVERY button (Classic/Sprint silently apply Deep Work) left the whole gate
    /// green, since the clicked (first) button still correctly yielded `.deepWork`. The three preset
    /// buttons switched from `.bordered` to `.borderless` (round 14) specifically so this could
    /// drive a REAL `performClick(nil)`, the same technique
    /// `popoverRenderedSettingsButtonOpensTheRealWindow` already uses — `.bordered` was confirmed
    /// NOT to materialize as an `NSButton` in this headless host.
    ///
    /// Round 15's parameterization over all three buttons still left the `.classic` CASE vacuous
    /// (review round 16 — stage-1, stage-2, AND test-adequacy each independently found and
    /// mutation-confirmed this): the starting fixture, `makeStoredRhythm()`, is EXACTLY Classic's
    /// four numbers, so for `target == .classic` the assertion below already held BEFORE the click
    /// ever ran — `Button(preset.displayName, action: preset == .classic ? {} : presetAction(preset))`
    /// (Classic silently does nothing when clicked) left the whole app bundle green. The starting
    /// rhythm now always differs from `target`, whichever preset that iteration is, with an
    /// explicit pre-click sanity check so this specific vacuity cannot silently return.
    @Test(
        "each preset button's real, hosted NSButton click genuinely adopts THAT preset — not merely that presetAction's closure works when called directly, that the FIRST button alone is wired, or that the fixture already started there (AC-01/AC-05, review round 14 R14-4; round 15; round 16)",
        arguments: RhythmPreset.allCases
    )
    func presetActionRealHostedButtonClickAdoptsThePreset(_ target: RhythmPreset) throws {
        // Never `target` itself, whatever `target` is this iteration.
        let startingPreset: RhythmPreset = target == .deepWork ? .sprint : .deepWork
        let stored = AppSettings(
            focusDuration: startingPreset.focusDuration, shortBreakDuration: startingPreset.shortBreakDuration,
            longBreakDuration: startingPreset.longBreakDuration, focusesBeforeLongBreak: startingPreset.focusesBeforeLongBreak,
            overtimeEnabled: true, autoStartEnabled: false
        )
        let sessionController = SessionController(clock: TestClock())
        let settingsController = makeSettingsController(loaded: stored)
        let windowController = SettingsWindowController(settingsController: settingsController) {
            AnyView(SettingsView(
                settingsController: settingsController, sessionController: sessionController, storedRhythmAtLaunch: stored
            ))
        }
        defer { windowController.window?.close() }
        windowController.show()
        let contentView = try #require(windowController.window?.contentView)
        contentView.layoutSubtreeIfNeeded()

        let buttons = findAllButtons(in: contentView)
        // `.borderless` bridges the three preset buttons to real `NSButton`s (the point of round
        // 14's style change), and `findAllButtons` walks the WHOLE tree depth-first, so on a host
        // where a checkbox `Toggle` is an `NSButton` it also picks up the two rendered later in
        // `body` — five, in render order. On a host where it is not (`HostedToggleBridging`), the
        // three preset buttons are all there is. Either way the count is exact, and the preset
        // buttons come first. `#require`, not `#expect`, before `buttons[index]` below (review
        // round 9, R9-F6 — R7-F8's class, missed by round 8's sweep): with fewer buttons the index
        // trapped, the host restarted, and the summary understated the run (mutation SV-preset).
        let expectedButtonCount = 3 + HostedToggleBridging.checkboxButtons(for: 2)
        try #require(
            buttons.count == expectedButtonCount,
            "sanity: the three preset buttons, and the two toggle checkboxes where this host bridges them, must all be found — expected \(expectedButtonCount)"
        )
        #expect(
            settingsController.activeRhythm != .preset(target),
            "sanity: must not already be on the preset this iteration clicks, or the click below cannot prove anything (review round 16's own undetected .classic vacuity)"
        )

        // `RhythmPreset.allCases` order (deepWork, classic, sprint) matches `body`'s literal
        // `ForEach`, rendered before the toggles — `findAllButtons` walks depth-first in that same
        // render order, so `buttons[i]` is `RhythmPreset.allCases[i]`'s own button.
        let index = try #require(RhythmPreset.allCases.firstIndex(of: target))
        buttons[index].performClick(nil)

        #expect(
            settingsController.activeRhythm == .preset(target),
            "the real, hosted button AT THIS POSITION's own click must apply THIS preset — a swap (e.g. every button hardcoded to apply Deep Work, round 15's own undetected mutation) would leave Classic/Sprint's own clicks silently applying the wrong preset"
        )
    }

    /// Residual, honestly (review round 17, test-adequacy — CONFIRMED by mutation): the test below
    /// proves each field's label as its `TextField`'s PLACEHOLDER — visible only while the field is
    /// EMPTY. Every field is seeded from the stored rhythm at `SettingsFormModel.init`, so in
    /// normal use they are never empty, and the separate, always-visible `Text(label)` sitting
    /// beside each field (`SettingsView.swift`'s `durationField`) is asserted by nothing:
    /// `Text(label)` → `Text("")` leaves the whole app bundle green. The same gap, same root
    /// cause, applies to the three preset buttons' TITLES (`Button(preset.displayName, ...)`) —
    /// their ACTIONS are thoroughly proven (`presetActionRealHostedButtonClickAdoptsThePreset`
    /// above), but swapping which preset's NAME labels which button, while leaving actions correct,
    /// is caught by nothing either.
    ///
    /// Investigated, not merely asserted as closed: UNCONSTRAINED width discriminates only the
    /// widest label (`thresholdFieldLabel`, "Focuses before long break") — the other three never
    /// become the form's widest row. A width-CONSTRAINED wrap comparison (the `activeRhythmLabel`
    /// technique) DOES measurably discriminate all four fields' labels at a narrow frame (measured:
    /// a 160pt frame yields a clean 24–56pt height delta per field, blanked vs real) — but closing
    /// it properly would mean either a fragile hardcoded expected-height constant (the exact
    /// `wrapThreshold` brittleness round 15/16 already flagged and worked to avoid), or an
    /// independently-composed reference re-implementing this view's much larger body (the
    /// `hostedWidthMatchesAnIndependentlyComposedReference` fragility round 15 already flagged for
    /// a MUCH smaller view). Deferred rather than shipped fragile — tracked here and in
    /// `test-plan.md` rather than silently assumed closed.
    @Test("the four rhythm fields render with their OWN label as the real, hosted NSTextField's placeholder — not merely as unused constants (review round 11, R11-4: R10's label constants were asserted only as values, never as what body actually hands the TextField — all seven were swappable to \"x\" with the whole app bundle green)")
    func fieldLabelsRenderAsThePlaceholderOnTheRealHostedTextFields() throws {
        let stored = makeStoredRhythm()
        let sessionController = SessionController(clock: TestClock())
        let settingsController = makeSettingsController(loaded: stored)
        let windowController = SettingsWindowController(settingsController: settingsController) {
            AnyView(SettingsView(
                settingsController: settingsController, sessionController: sessionController,
                storedRhythmAtLaunch: stored
            ))
        }
        defer { windowController.window?.close() }
        windowController.show()
        let contentView = try #require(windowController.window?.contentView)
        contentView.layoutSubtreeIfNeeded()

        let fields = findAllTextFields(in: contentView)
        // Positional, not set-based (review round 12, R12-6): `isSuperset(of:)` only proves the
        // SET of four placeholders is present, so exchanging which field carries which label
        // (focus mislabelled "Short break (minutes)" and vice versa) left the set unchanged and
        // this test green — mutation-proven. `body` renders the four `durationField` calls in a
        // fixed literal order (focus, short break, long break, threshold), and `findAllTextFields`
        // walks the view tree depth-first in that same render order, so each found field is paired
        // with the ONE label it must carry, not merely checked against the whole set.
        #expect(fields.count == 4, "sanity: exactly the four rhythm fields must be found")
        let expectedLabels = [
            SettingsView.focusFieldLabel, SettingsView.shortBreakFieldLabel,
            SettingsView.longBreakFieldLabel, SettingsView.thresholdFieldLabel,
        ]
        for (field, expectedLabel) in zip(fields, expectedLabels) {
            #expect(
                field.placeholderString == expectedLabel,
                "a field at this position in the rendered form must carry exactly its own label — a swap with a neighbor is what the set-based check above cannot catch"
            )
        }
        // `.accessibilityLabel(label)` itself (review round 10's B4, silently unaddressed —
        // re-verified round 11, R11-8) is STILL unreachable even from these real, hosted
        // `fields` — `fields.map { $0.accessibilityLabel() }` returns `nil` for all four,
        // confirming the finding at this suite's tail empirically rather than by assertion alone.
        // The heading (`Text`) and the two `Toggle` labels are an honest residual, recorded here
        // rather than silently — matching B3's precedent (`popoverRenderedSettingsButtonOpensTheRealWindow`).
        // SwiftUI's `Text` renders no AppKit text control at all, and a SwiftUI `Toggle`'s label
        // has the same "renders as a nested SwiftUI layer, not an AppKit `title`/`stringValue`"
        // shape `findAllButtons`'s own doc already documents for `Button` — neither is
        // introspectable through this window's real, hosted AppKit tree.
    }

    /// Selects one of `SettingsFormModel`'s four fields, so the render-site test below can be
    /// parameterized over all four instead of the focus field alone (review round 15, stage-1 +
    /// test-adequacy, independently confirmed by both): round 14's R14-1 fix, and its own doc
    /// comment's generalization ("every typed duration would silently stop validating"), covered
    /// ONLY `fields.first` — mutation-proven, both `onCommit: {}` and `text: $model.focusText` on
    /// the OTHER three lines (`SettingsView.swift`'s `durationField` calls for short break, long
    /// break, threshold) left the whole app bundle green. `index` matches `body`'s declared
    /// render order (focus, short break, long break, threshold), the same order
    /// `findAllTextFields` walks depth-first.
    @MainActor
    enum RhythmField: CaseIterable {
        case focus, shortBreak, longBreak, threshold

        var index: Int {
            switch self {
            case .focus: return 0
            case .shortBreak: return 1
            case .longBreak: return 2
            case .threshold: return 3
            }
        }

        /// A value distinct from every field's default in `makeStoredRhythm()`, so a `text:`
        /// binding swapped to a NEIGHBOR's property is visible in `stringValue` before any commit.
        var testText: String {
            switch self {
            case .focus: return "7"
            case .shortBreak: return "3"
            case .longBreak: return "11"
            case .threshold: return "6"
            }
        }

        func apply(_ text: String, to model: SettingsFormModel) {
            switch self {
            case .focus: model.focusText = text
            case .shortBreak: model.shortBreakText = text
            case .longBreak: model.longBreakText = text
            case .threshold: model.thresholdText = text
            }
        }

        func isCommitted(in controller: SettingsController) -> Bool {
            switch self {
            case .focus: return controller.focusDuration == .seconds(420)
            case .shortBreak: return controller.shortBreakDuration == .seconds(180)
            case .longBreak: return controller.longBreakDuration == .seconds(660)
            case .threshold: return controller.focusesBeforeLongBreak == 6
            }
        }

        /// A SECOND value, distinct from `testText`, for the WRITE-direction check (review round
        /// 16): `testText`/`isCommitted` above only prove the READ direction (model → field) — set
        /// the model, then commit, then check the controller. They say nothing about whether a
        /// keystroke in the REAL field ever reaches the model at all, since committing always goes
        /// through the model's own text regardless of what the AppKit control displays.
        var writeText: String {
            switch self {
            case .focus: return "9"
            case .shortBreak: return "4"
            case .longBreak: return "13"
            case .threshold: return "8"
            }
        }

        func isWriteCommitted(in controller: SettingsController) -> Bool {
            switch self {
            case .focus: return controller.focusDuration == .seconds(540)
            case .shortBreak: return controller.shortBreakDuration == .seconds(240)
            case .longBreak: return controller.longBreakDuration == .seconds(780)
            case .threshold: return controller.focusesBeforeLongBreak == 8
            }
        }

        /// AC-03/AC-04's invalid-commit error accessor (review round 16): closes the gap stage-1 +
        /// test-adequacy independently found and mutation-confirmed — `shortBreakError` and
        /// `longBreakError` were asserted by ZERO tests anywhere in the repo, so
        /// `case .invalid: shortBreakError = nil` (silently swallowing AC-03's own required
        /// message) left the whole 345-test app bundle green. `-5` is invalid for all four fields
        /// (negative fails both `RhythmDurationValidator`'s and `LongBreakThresholdValidator`'s
        /// floor check); the three DURATION fields share `RhythmDurationValidator.errorMessage`,
        /// threshold has its own.
        var invalidText: String { "-5" }

        var expectedInvalidMessage: String {
            switch self {
            case .focus, .shortBreak, .longBreak: return RhythmDurationValidator.errorMessage
            case .threshold: return LongBreakThresholdValidator.errorMessage
            }
        }

        func error(in model: SettingsFormModel) -> String? {
            switch self {
            case .focus: return model.focusError
            case .shortBreak: return model.shortBreakError
            case .longBreak: return model.longBreakError
            case .threshold: return model.thresholdError
            }
        }
    }

    /// `commitFocusTextRefusesAnInvalidValue`/similar tests below all drive `model.commitFocusText()`
    /// or `sut.presetAction(_:)` DIRECTLY — proving the underlying model/closure works, never that
    /// `body`'s own `TextField(text:onCommit:)` arguments are still wired to it (review round 14,
    /// R14-1, stage-1 traceability; parameterized round 15 over all four fields and BOTH bindings,
    /// stage-1 + test-adequacy): `onCommit: {}` at the render site (`durationField`'s calls in
    /// `SettingsView.body`) left the whole gate green — every typed duration would silently stop
    /// validating and stop staging, making AC-03/AC-04 and US-03 entirely unreachable through the
    /// real window. A SEPARATE mutation class — `text: $model.focusText` on every field, routing
    /// every keystroke to the SAME property — also left the gate green, since committing through
    /// the model directly (bypassing the visual binding) still succeeds regardless of what's
    /// actually displayed; this test now also checks the real field's OWN `stringValue` before
    /// committing, which that mutation collapses to a value shared with the focus field. Uses the
    /// SAME technique R11-4 established: a real `NSWindow`, `findAllTextFields`, and
    /// `field.sendAction` — the exact call AppKit itself makes when the Engineer presses Return.
    @Test(
        "each rhythm field's real, hosted NSTextField genuinely displays, WRITES, and commits through body's OWN bindings — not merely that committing through the model works directly (AC-02/AC-03/AC-04/US-03, review round 14 R14-1; round 15; round 16 adds the write direction)",
        arguments: RhythmField.allCases
    )
    func rhythmFieldRealHostedTextFieldDisplaysAndCommits(_ field: RhythmField) throws {
        let stored = makeStoredRhythm()
        let sessionController = SessionController(clock: TestClock())
        let settingsController = makeSettingsController(loaded: stored)
        let model = SettingsFormModel(controller: settingsController)
        let windowController = SettingsWindowController(settingsController: settingsController) {
            AnyView(SettingsView(model: model, sessionController: sessionController, storedRhythmAtLaunch: stored, persistence: nil, notificationSoundModel: nil, worklogModel: nil, appChrome: nil, globalShortcuts: nil))
        }
        defer { windowController.window?.close() }
        windowController.show()
        let contentView = try #require(windowController.window?.contentView)
        contentView.layoutSubtreeIfNeeded()

        let fields = findAllTextFields(in: contentView)
        // `#require`, not `#expect`, before the index (review round 9, R9-F6 — R7-F8's class).
        try #require(fields.count == 4, "sanity: exactly the four rhythm fields must be found")
        let target = fields[field.index]

        // Set through the SAME model `body`'s TextField binds `text` to, then trigger the REAL,
        // hosted field's own action — not `model.commitFocusText()` (etc.) directly, which would
        // prove nothing about whether `body` still hands either binding to the rendered TextField
        // at THIS position.
        field.apply(field.testText, to: model)
        contentView.layoutSubtreeIfNeeded()

        #expect(
            target.stringValue == field.testText,
            "the field at this position must display THIS field's own bound text — a text: binding swapped to a neighbor's property (round 15's own undetected mutation) would show a different value here"
        )

        target.sendAction(target.action, to: target.target)

        #expect(
            field.isCommitted(in: settingsController),
            "the real, hosted field's own commit action must reach production's onCommit — a swapped or dropped onCommit at the render site would leave this untouched"
        )

        // The WRITE direction, separately (review round 16, stage-1 + test-adequacy — CONFIRMED by
        // mutation: a read-only `Binding(get: { text.wrappedValue }, set: { _ in })` at the render
        // site left the whole 345-test app bundle green, since every check above sets the MODEL
        // directly and never moves text from the FIELD into it). `stringValue =` alone does NOT
        // propagate into SwiftUI's binding — `controlTextDidChange` is the actual AppKit delegate
        // callback that does, the same one a genuine keystroke triggers.
        target.stringValue = field.writeText
        target.delegate?.controlTextDidChange?(Notification(name: NSControl.textDidChangeNotification, object: target))
        target.sendAction(target.action, to: target.target)

        #expect(
            field.isWriteCommitted(in: settingsController),
            "typing into the real, hosted field must reach the model's own text property through body's text: binding — a read-only or dropped binding would leave the model (and so the controller) still holding the EARLIER value, with the field visually showing the new one"
        )
    }

    /// The sibling gap to the one above, for AC-01/AC-07/US-08 (review round 14, R14-3, stage-1
    /// traceability; round 15 stage-1 + test-adequacy, independently confirmed): the round-14 test
    /// fixed ONLY auto-start's render site, and its own "sanity" assertion on overtime
    /// (`overtimeEnabled: false` → `.off`) was VACUOUS — `.constant(false)` on the OVERTIME toggle
    /// satisfies that fixture exactly, so it left the whole app bundle green. Two scenarios, each
    /// putting a DIFFERENT toggle at its non-default value, close both: scenario A proves overtime
    /// (`.on`, non-default) while auto-start's `.off` there is genuinely a sanity check only;
    /// scenario B (round 14's original) proves auto-start while overtime's `.off` there is the
    /// sanity check. `buttons.suffix(2)` (round 15, not a hardcoded `[3]`/`[4]`) survives an
    /// unrelated reorder of other content — `body` renders nothing button-shaped after the two
    /// `Toggle`s, so they are always the last two found, in declared order (overtime then
    /// auto-start).
    ///
    /// Enabled only where there is a checkbox to read (`HostedToggleBridging`): on macOS 27.2.1 a
    /// hosted `Toggle` is no `NSButton` and exposes no `state`, so on such a host NOTHING proves
    /// the rendered checkbox reflects its own binding — the binding tests below still prove the
    /// `Binding` values, not that `body` hands each one to the right `Toggle`. Recorded as open
    /// debt in `docs/features/settings-presets/sad.md` §11, with its exit condition.
    @Test(
        "each toggle's real, hosted NSButton checkbox reflects the controller's OWN value at its position — not a placeholder shared with its sibling (AC-01/AC-07/US-08, review round 14 R14-3; round 15)",
        .enabled("this host renders a checkbox Toggle as an NSButton, so its state can be read") {
            await HostedToggleBridging.checkboxToggleIsAnNSButton
        },
        arguments: [
            (overtimeEnabled: true, autoStartEnabled: false),
            (overtimeEnabled: false, autoStartEnabled: true),
        ]
    )
    func toggleRealHostedCheckboxesReflectTheirOwnValues(_ scenario: (overtimeEnabled: Bool, autoStartEnabled: Bool)) throws {
        let stored = AppSettings(
            focusDuration: .seconds(1500), shortBreakDuration: .seconds(300),
            longBreakDuration: .seconds(900), focusesBeforeLongBreak: 4,
            overtimeEnabled: scenario.overtimeEnabled, autoStartEnabled: scenario.autoStartEnabled
        )
        let sessionController = SessionController(clock: TestClock())
        let settingsController = makeSettingsController(loaded: stored)
        let windowController = SettingsWindowController(settingsController: settingsController) {
            AnyView(SettingsView(
                settingsController: settingsController, sessionController: sessionController, storedRhythmAtLaunch: stored
            ))
        }
        defer { windowController.window?.close() }
        windowController.show()
        let contentView = try #require(windowController.window?.contentView)
        contentView.layoutSubtreeIfNeeded()

        let buttons = findAllButtons(in: contentView)
        // 5, not 2: since round 14 (R14-4) switched the three preset buttons to `.borderless`,
        // they now ALSO bridge to real `NSButton`s, and `findAllButtons` walks the whole tree —
        // the two toggle checkboxes come back at the END, after the three preset buttons `body`
        // renders first (`presetPicker` before the `Toggle`s). `suffix(2)`, not a hardcoded
        // `[3]`/`[4]` (review round 15, test-adequacy): survives a reorder of unrelated content
        // elsewhere in the form, since nothing button-shaped renders after the two `Toggle`s.
        // `#require` before the force-unwraps below (review round 8, R8-F8 — R7-F8's class).
        try #require(buttons.count == 5, "sanity: the three preset buttons AND the two toggle checkboxes must all be found")
        let toggleCheckboxes = buttons.suffix(2)
        let overtimeCheckbox = toggleCheckboxes.first!
        let autoStartCheckbox = toggleCheckboxes.last!

        #expect(
            overtimeCheckbox.state == (scenario.overtimeEnabled ? .on : .off),
            "the FIRST checkbox must reflect overtimeEnabled specifically — a render site bound to a placeholder (round 15's own undetected mutation) would show the same state regardless of the controller's real value"
        )
        #expect(
            autoStartCheckbox.state == (scenario.autoStartEnabled ? .on : .off),
            "the SECOND checkbox must reflect autoStartEnabled specifically — a render site bound to a placeholder (round 14's own undetected mutation, R14-3) would show the same state regardless of the controller's real value"
        )

        // Residual, honestly (review round 17, stage-1 + test-adequacy — three techniques tried and
        // confirmed NOT to work, so this is recorded rather than silently left implied-closed):
        // (1) a real `performClick(nil)` on either checkbox does not flip its controller value in
        // this headless host; (2) `checkbox.state = ...; checkbox.sendAction(...)` — the AppKit
        // pair that closed the analogous gap for text fields via `controlTextDidChange` — ALSO does
        // not propagate for a SwiftUI `Toggle`'s bridged checkbox; only the GETTER half (the
        // rendered control reflects state) is provable this way. The SETTER half is proven
        // separately by `overtimeBindingReadsAndWrites`/`autoStartBindingReadsAndWrites` driving the
        // `Binding` properties directly — a mutation swapping `body`'s BINDING for a placeholder is
        // closed by the assertions above; a mutation swapping which LABEL decorates which position
        // (`Toggle(Self.autoStartToggleLabel, isOn: overtimeBinding)` / `Toggle(Self
        // .overtimeToggleLabel, isOn: autoStartBinding)` — bindings unchanged, only the visible text
        // swapped, so the Engineer sees "Auto-start" next to the checkbox that actually toggles
        // overtime) is NOT closed by anything: SwiftUI's `Toggle` bridges to a checkbox whose
        // AppKit `title`/`accessibilityLabel` both come back empty (probed) — the label renders as
        // a nested SwiftUI layer, the same shape `findAllButtons`'s own doc documents for `Button`
        // — and (3) the unconstrained form width, which DOES discriminate the analogous gap for
        // `activeRhythmLabelRendersAtItsOwnRenderSite`, measured IDENTICAL (273.0) with and without
        // this exact label swap — neither toggle row is ever the form's widest content, regardless
        // of which label decorates it. Tracked as an open residual, not silently assumed closed.
    }

    @Test("overtimeBinding — the EXACT Binding the rendered Toggle carries — both reads the controller's value and writes an edit through to it (AC-01/AC-02, review round 5, NEW-1a)")
    func overtimeBindingReadsAndWrites() {
        let stored = makeStoredRhythm() // overtimeEnabled: true
        let sessionController = SessionController(clock: TestClock())
        let settingsController = makeSettingsController(loaded: stored)
        let sut = SettingsView(
            settingsController: settingsController, sessionController: sessionController, storedRhythmAtLaunch: stored
        )

        #expect(sut.overtimeBinding.wrappedValue == true, "the getter must reflect the controller's current value")
        sut.overtimeBinding.wrappedValue = false
        #expect(settingsController.overtimeEnabled == false, "the setter must reach the controller")
    }

    @Test("autoStartBinding — the EXACT Binding the rendered Toggle carries — both reads the controller's value and writes an edit through to it (AC-01/US-08, review round 5, NEW-1a)")
    func autoStartBindingReadsAndWrites() {
        let stored = makeStoredRhythm() // autoStartEnabled: false
        let sessionController = SessionController(clock: TestClock())
        let settingsController = makeSettingsController(loaded: stored)
        let sut = SettingsView(
            settingsController: settingsController, sessionController: sessionController, storedRhythmAtLaunch: stored
        )

        #expect(sut.autoStartBinding.wrappedValue == false, "the getter must reflect the controller's current value")
        sut.autoStartBinding.wrappedValue = true
        #expect(settingsController.autoStartEnabled == true, "the setter must reach the controller")
    }

    @Test("timingNoteTexts carries the EXACT wording for each condition, not just SOME text (AC-06/AC-07, review round 5, NEW-1a)")
    func timingNoteTextsCarriesTheDistinctWording() {
        let stored = makeStoredRhythm()
        let sessionController = SessionController(clock: TestClock())
        sessionController.applyCommittedSettings(stored, isLaunchSeed: true)
        sessionController.start(focusDuration: stored.focusDuration, title: nil)

        // Auto-start alone staged — must render EXACTLY the next-boundary wording, never the
        // next-segment one (a mutation swapping the two branches' strings would still pass any
        // test that only checks "is there a note", per the review's NEW-1a finding).
        let settingsController = makeSettingsController(loaded: stored)
        settingsController.setAutoStartEnabled(!stored.autoStartEnabled)
        let sut = SettingsView(
            settingsController: settingsController, sessionController: sessionController, storedRhythmAtLaunch: stored
        )

        #expect(sut.timingNoteTexts == [SettingsTimingNoteFormatter.nextBoundaryNote])
    }

    @Test("timingNoteTexts includes the reopened-after-commit note from the COMMITTED-side disjunct alone, with nothing staged this window (AC-06/AC-07, review round 5, NEW-1a)")
    func timingNoteTextsIncludesTheCommittedSideNoteAlone() {
        let stored = makeStoredRhythm()
        let sessionController = SessionController(clock: TestClock())
        sessionController.applyCommittedSettings(stored, isLaunchSeed: true)
        sessionController.start(focusDuration: stored.focusDuration, title: nil)

        // A live commit already happened THIS run (not a launch seed), so the committed-side
        // `hasPendingSegmentRhythmChange` (no-argument) is what must carry the note — nothing is
        // staged in the fresh window below, so the staged-candidate disjunct is false throughout.
        let changed = AppSettings(
            focusDuration: .seconds(3000), shortBreakDuration: stored.shortBreakDuration,
            longBreakDuration: stored.longBreakDuration, focusesBeforeLongBreak: stored.focusesBeforeLongBreak,
            overtimeEnabled: stored.overtimeEnabled, autoStartEnabled: stored.autoStartEnabled
        )
        sessionController.applyCommittedSettings(changed) // isLaunchSeed: false — a live commit
        #expect(sessionController.hasPendingSegmentRhythmChange, "sanity: the committed-side property must be true")

        let settingsController = makeSettingsController(loaded: changed) // freshly reopened, nothing staged
        let sut = SettingsView(
            settingsController: settingsController, sessionController: sessionController, storedRhythmAtLaunch: stored
        )
        #expect(
            !sessionController.hasPendingSegmentRhythmChange(against: settingsController.stagedSettings),
            "sanity: the staged-candidate disjunct must be false — nothing is staged this window"
        )

        #expect(
            sut.timingNoteTexts == [SettingsTimingNoteFormatter.nextSegmentNote],
            "the committed-side disjunct alone must still render the note on a reopen with nothing staged"
        )
    }

    @Test("restoredDifferencesText carries the EXACT field names, not just SOME text (AC-09, review round 5, NEW-1a)")
    func restoredDifferencesTextCarriesTheFieldNames() {
        let launchStored = makeStoredRhythm()
        let changedStoredRhythm = AppSettings(
            focusDuration: .seconds(3000), shortBreakDuration: launchStored.shortBreakDuration,
            longBreakDuration: launchStored.longBreakDuration,
            focusesBeforeLongBreak: launchStored.focusesBeforeLongBreak,
            overtimeEnabled: launchStored.overtimeEnabled, autoStartEnabled: launchStored.autoStartEnabled
        )
        let sessionController = SessionController(clock: TestClock())
        sessionController.applyCommittedSettings(launchStored, isLaunchSeed: true)
        sessionController.start(focusDuration: launchStored.focusDuration, title: nil)
        sessionController.applyCommittedSettings(changedStoredRhythm, isLaunchSeed: true)

        let sut = SettingsView(
            settingsController: makeSettingsController(loaded: changedStoredRhythm),
            sessionController: sessionController, storedRhythmAtLaunch: launchStored
        )

        #expect(sut.restoredDifferencesText == "This session is running on its own focus length — set before your rhythm last changed.")
    }

    /// The single-field case above cannot tell field ORDER or the `", "` separator from any other
    /// arrangement — with only one name in the list, there is nothing to order or separate. Three
    /// NON-adjacent fields (skipping `shortBreakDuration` and `focusesBeforeLongBreak` in between)
    /// pins both: the names must appear in `RestoredRhythmField.allCases`' own declared order, not
    /// insertion/diff-detection order, and joined by exactly `", "` (review round 13, R13-10) — a
    /// mutation reversing the list or swapping the separator for `" / "` previously passed every
    /// existing test undetected.
    @Test("restoredDifferencesText joins THREE differing fields in allCases' own order with the exact \", \" separator, not just any arrangement (AC-09, review round 13, R13-10)")
    func restoredDifferencesTextOrdersAndSeparatesThreeFields() {
        let launchStored = makeStoredRhythm()
        let changedStoredRhythm = AppSettings(
            focusDuration: .seconds(3000), shortBreakDuration: launchStored.shortBreakDuration,
            longBreakDuration: .seconds(2400), focusesBeforeLongBreak: launchStored.focusesBeforeLongBreak,
            overtimeEnabled: !launchStored.overtimeEnabled, autoStartEnabled: launchStored.autoStartEnabled
        )
        let sessionController = SessionController(clock: TestClock())
        sessionController.applyCommittedSettings(launchStored, isLaunchSeed: true)
        sessionController.start(focusDuration: launchStored.focusDuration, title: nil)
        sessionController.applyCommittedSettings(changedStoredRhythm, isLaunchSeed: true)

        let sut = SettingsView(
            settingsController: makeSettingsController(loaded: changedStoredRhythm),
            sessionController: sessionController, storedRhythmAtLaunch: launchStored
        )

        #expect(
            sut.restoredDifferencesText
                == "This session is running on its own focus length, long break, overtime — set before your rhythm last changed."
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
            model: validModel, sessionController: sessionController, storedRhythmAtLaunch: stored,
            persistence: nil, notificationSoundModel: nil, worklogModel: nil, appChrome: nil, globalShortcuts: nil
        ))
        hostingValid.layout()
        let validHeight = hostingValid.fittingSize.height

        let invalidModel = SettingsFormModel(controller: makeSettingsController(loaded: stored))
        invalidModel.focusText = "-5"
        invalidModel.commitFocusText()
        #expect(invalidModel.focusError != nil, "the model itself must have refused the value")
        let hostingInvalid = NSHostingView(rootView: SettingsView(
            model: invalidModel, sessionController: sessionController, storedRhythmAtLaunch: stored,
            persistence: nil, notificationSoundModel: nil, worklogModel: nil, appChrome: nil, globalShortcuts: nil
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
            model: validModel, sessionController: sessionController, storedRhythmAtLaunch: stored,
            persistence: nil, notificationSoundModel: nil, worklogModel: nil, appChrome: nil, globalShortcuts: nil
        ))
        hostingValid.layout()
        let validHeight = hostingValid.fittingSize.height

        let invalidModel = SettingsFormModel(controller: makeSettingsController(loaded: stored))
        invalidModel.thresholdText = "0"
        invalidModel.commitThresholdText()
        #expect(invalidModel.thresholdError != nil, "the model itself must have refused the value")
        let hostingInvalid = NSHostingView(rootView: SettingsView(
            model: invalidModel, sessionController: sessionController, storedRhythmAtLaunch: stored,
            persistence: nil, notificationSoundModel: nil, worklogModel: nil, appChrome: nil, globalShortcuts: nil
        ))
        hostingInvalid.layout()
        let invalidHeight = hostingInvalid.fittingSize.height

        #expect(invalidHeight > validHeight, "the threshold's inline error text must actually render and add height versus the valid case")
    }

    /// Closes the gap `inlineErrorRendersOnInvalidCommit`/`thresholdErrorRendersOnInvalidCommit`
    /// above leave open (review round 16, stage-1 + test-adequacy, independently found and
    /// mutation-confirmed): those two prove only the FOCUS and THRESHOLD fields' errors render —
    /// `shortBreakError`/`longBreakError` (`SettingsFormModel.commitShortBreakText`/
    /// `commitLongBreakText`'s `.invalid` branches) were asserted by ZERO tests, so silently
    /// swallowing either (`case .invalid: break`) left the whole app bundle green: the Engineer's
    /// invalid Short break/Long break entry would refuse silently, with no plain-language message,
    /// which is exactly what AC-03 forbids. Parameterized over all four fields for the same reason
    /// `rhythmFieldRealHostedTextFieldDisplaysAndCommits` above is — checks both the model's own
    /// per-field error property AND that the render site actually grows (the render-site half
    /// those two hand-written tests already established, now generalized).
    ///
    /// Residual, honestly (review round 17, stage-1): this proves an error renders SOMEWHERE, never
    /// at its OWN field specifically — exchanging `error: model.shortBreakError` and `error: model
    /// .longBreakError` between the two `durationField` calls (`SettingsView.swift`) is undetected,
    /// since both fields' `.invalid` branch produces the IDENTICAL `RhythmDurationValidator
    /// .errorMessage` string. Unlike the label-swap gap noted elsewhere in this file, this is not a
    /// missed technique but a GENUINELY unclosable one by any layout signal: the rendered TEXT is
    /// byte-identical whichever field it is attached to, so no width/height comparison — however
    /// constructed — could ever distinguish the two. `NSHostingView`'s bridged accessibility tree
    /// (which WOULD carry positional row identity) is also empty until attached to a real,
    /// on-screen window, per this file's other established findings. Left open, not silently
    /// assumed closed.
    @Test(
        "each rhythm field's invalid commit surfaces its OWN error, with its OWN plain-language message, and renders it (AC-03/AC-04, review round 16)",
        arguments: RhythmField.allCases
    )
    func rhythmFieldInvalidCommitSurfacesItsOwnError(_ field: RhythmField) {
        let sessionController = SessionController(clock: TestClock())
        let stored = makeStoredRhythm()

        let validModel = SettingsFormModel(controller: makeSettingsController(loaded: stored))
        let hostingValid = NSHostingView(rootView: SettingsView(
            model: validModel, sessionController: sessionController, storedRhythmAtLaunch: stored,
            persistence: nil, notificationSoundModel: nil, worklogModel: nil, appChrome: nil, globalShortcuts: nil
        ))
        hostingValid.layout()
        let validHeight = hostingValid.fittingSize.height

        let invalidModel = SettingsFormModel(controller: makeSettingsController(loaded: stored))
        field.apply(field.invalidText, to: invalidModel)
        switch field {
        case .focus: invalidModel.commitFocusText()
        case .shortBreak: invalidModel.commitShortBreakText()
        case .longBreak: invalidModel.commitLongBreakText()
        case .threshold: invalidModel.commitThresholdText()
        }
        #expect(
            field.error(in: invalidModel) == field.expectedInvalidMessage,
            "this field's OWN error property must carry its OWN plain-language message — silently swallowing it (round 16's own undetected mutation) would leave this nil"
        )
        let hostingInvalid = NSHostingView(rootView: SettingsView(
            model: invalidModel, sessionController: sessionController, storedRhythmAtLaunch: stored,
            persistence: nil, notificationSoundModel: nil, worklogModel: nil, appChrome: nil, globalShortcuts: nil
        ))
        hostingInvalid.layout()
        let invalidHeight = hostingInvalid.fittingSize.height

        #expect(invalidHeight > validHeight, "this field's inline error text must actually render and add height versus the valid case")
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

    @Test("body renders the settings-scoped notice even when a higher-ranked SESSION notice is also pending — reverting to a filter over the single globally-ranked pendingNotice would render nothing (AC-10, round 6, RD6-B)")
    func settingsNoticeRendersUnderAHigherRankedSessionNotice() async throws {
        let stored = makeStoredRhythm()
        let store = SpySessionStoring()
        await store.setShouldThrowOnWrite(true)
        let settingsStore = SpySettingsStoring()
        await settingsStore.setShouldThrowOnWrite(true)
        let coordinator = SessionPersistenceCoordinator(store: store, settingsStore: settingsStore)
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        coordinator.attach(to: controller)

        // Two consecutive session-write failures queue `.writeFailure` — it outranks
        // `.settingsWriteFailure` in the GLOBAL priority order.
        controller.start(focusDuration: .seconds(1500), title: nil)
        try await Task.sleep(for: .milliseconds(30))
        controller.pause()
        try await Task.sleep(for: .milliseconds(30))
        await coordinator.refreshPendingNotice()
        #expect(coordinator.pendingNotice == .writeFailure, "sanity: the session notice must already be the globally-ranked one")

        let sessionController = SessionController(clock: TestClock())
        let baseline = height(
            sessionController: sessionController, settingsController: makeSettingsController(loaded: stored), storedRhythmAtLaunch: stored
        )

        // Isolate the settings-write failure's OWN height contribution first, with no session
        // notice competing, exactly as `settingsWriteFailureNoticeRendersInline` does.
        let settingsOnlySettingsStore = SpySettingsStoring()
        await settingsOnlySettingsStore.setShouldThrowOnWrite(true)
        let settingsOnlyCoordinator = SessionPersistenceCoordinator(store: SpySessionStoring(), settingsStore: settingsOnlySettingsStore)
        _ = await settingsOnlyCoordinator.commitSettings(stored)
        #expect(settingsOnlyCoordinator.pendingSettingsNotice == .settingsWriteFailure)
        let hostingSettingsOnly = NSHostingView(rootView: SettingsView(
            settingsController: makeSettingsController(loaded: stored), sessionController: sessionController,
            storedRhythmAtLaunch: stored, persistence: settingsOnlyCoordinator
        ))
        hostingSettingsOnly.layout()
        let settingsOnlyNoticeHeight = hostingSettingsOnly.fittingSize.height

        // Now the settings write fails TOO, with the session notice already outranking it globally.
        _ = await coordinator.commitSettings(stored)
        #expect(coordinator.pendingNotice == .writeFailure, "sanity: the global ranking stays unaffected")
        #expect(coordinator.pendingSettingsNotice == .settingsWriteFailure, "sanity: the settings-scoped notice is set")

        let hosting = NSHostingView(rootView: SettingsView(
            settingsController: makeSettingsController(loaded: stored), sessionController: sessionController,
            storedRhythmAtLaunch: stored, persistence: coordinator
        ))
        hosting.layout()
        let withBothPending = hosting.fittingSize.height

        #expect(withBothPending > baseline, "the settings window must render SOMETHING when its own write just failed, even under a higher-ranked session notice")
        #expect(
            withBothPending == settingsOnlyNoticeHeight,
            "the rendered notice must be the SAME settings notice as the single-notice case — a filter over the global pendingNotice would render nothing here instead (it would equal baseline, not settingsOnlyNoticeHeight)"
        )
        withExtendedLifetime(controller) {}
    }

    @Test("the settings window's dismiss action clears the settings-scoped notice by value, leaving the higher-ranked session notice untouched (AC-10, round 6, RD6-C)")
    func dismissActionClearsTheSettingsScopedNoticeNotTheSessionOne() async throws {
        let stored = makeStoredRhythm()
        let store = SpySessionStoring()
        await store.setShouldThrowOnWrite(true)
        let settingsStore = SpySettingsStoring()
        await settingsStore.setShouldThrowOnWrite(true)
        let coordinator = SessionPersistenceCoordinator(store: store, settingsStore: settingsStore)
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        coordinator.attach(to: controller)

        controller.start(focusDuration: .seconds(1500), title: nil)
        try await Task.sleep(for: .milliseconds(30))
        controller.pause()
        try await Task.sleep(for: .milliseconds(30))
        await coordinator.refreshPendingNotice()
        #expect(coordinator.pendingNotice == .writeFailure, "sanity: the session notice must already be the globally-ranked one")

        _ = await coordinator.commitSettings(stored)
        #expect(coordinator.pendingSettingsNotice == .settingsWriteFailure, "sanity: the settings notice must be pending")

        let sessionController = SessionController(clock: TestClock())
        let sut = SettingsView(
            settingsController: makeSettingsController(loaded: stored), sessionController: sessionController,
            storedRhythmAtLaunch: stored, persistence: coordinator
        )

        guard let notice = coordinator.pendingSettingsNotice else {
            Issue.record("sanity: settings notice must be pending")
            return
        }
        sut.dismissSettingsNoticeAction(notice, persistence: coordinator)()
        try await Task.sleep(for: .milliseconds(30)) // the action's own Task runs asynchronously

        #expect(coordinator.pendingSettingsNotice == nil, "the settings-scoped notice must be cleared")
        #expect(
            coordinator.pendingNotice == .writeFailure,
            "the higher-ranked session notice must be untouched — reverting to the no-argument dismissNotice() would have cleared THIS one instead"
        )
        withExtendedLifetime(controller) {}
    }

    // G8's accessibility-label fix (SettingsView.swift's `durationField`) has no automated test
    // here: neither a bare `NSHostingView` after only `.layout()` NOR a real, on-screen, hosted
    // `NSWindow` (re-verified round 11, R11-8, via `fieldLabelsRenderAsThePlaceholderOnTheRealHostedTextFields`
    // above — `accessibilityLabel()` on the real `NSTextField`s it finds still returns `nil`)
    // exposes SwiftUI's `.accessibilityLabel(label)` through AppKit's accessibility protocol in
    // this headless test host. Round 10 silently left this unaddressed despite recording "None
    // deferred, none dismissed" — this remains a manual VoiceOver check, tracked alongside spec
    // §6's other still-`unmeasured` accessibility row (`tasks/tracker.md`'s known-incomplete list,
    // owner Andrii R) rather than claimed as automatically verified.
}

/// review round 2, R2-F6 — the whole "Notifications & Sound" section (`NotificationSoundSectionView`
/// + `RecentTaskHistoryView`) was reachable by no test: `NotificationSoundSettingsModel`,
/// `NotificationSoundSettingsMuteTests`, and `NotificationSoundSettingsHistoryTests` all drove the
/// MODEL directly — `SettingsView`'s own `if let notificationSoundModel { ... }` block, and the
/// `.task { await notificationSoundModel?.refresh() }` that loads it, could be deleted with the
/// whole gate green, silently making AC-10's declined-permission guidance and AC-05's removal
/// affordance both unreachable in the real Settings window.
@MainActor
@Suite("SettingsView — Notifications & Sound section (AC-05/AC-10/AC-11, review round 2 R2-F6)")
struct SettingsViewNotificationSoundSectionTests {


    private func makeStoredRhythm() -> AppSettings {
        AppSettings(
            focusDuration: .seconds(1500), shortBreakDuration: .seconds(300),
            longBreakDuration: .seconds(900), focusesBeforeLongBreak: 4,
            overtimeEnabled: true, autoStartEnabled: false
        )
    }

    @Test("with a notificationSoundModel supplied, the settings window renders taller than with none — the whole section actually shows")
    func sectionRendersWhenModelSupplied() {
        let stored = makeStoredRhythm()
        let sessionController = SessionController(clock: TestClock())

        let withoutSection = NSHostingView(rootView: SettingsView(
            settingsController: SettingsController(loaded: stored), sessionController: sessionController,
            storedRhythmAtLaunch: stored
        ))
        withoutSection.layout()
        let baseline = withoutSection.fittingSize.height

        let model = NotificationSoundSettingsModel.forTesting(enrichmentStore: FakeMuteEnrichmentStoring())
        let withSection = NSHostingView(rootView: SettingsView(
            settingsController: SettingsController(loaded: stored), sessionController: sessionController,
            storedRhythmAtLaunch: stored, notificationSoundModel: model, worklogModel: nil
        ))
        withSection.layout()
        let withSectionHeight = withSection.fittingSize.height

        #expect(withSectionHeight > baseline, "the Notifications & Sound section must actually render when a model is supplied, not just be reachable in code")
    }

    @Test("with a declined notification permission, the guidance text renders (AC-10) — the window is taller than with an authorized one")

    func declinedPermissionGuidanceRenders() async {
        let stored = makeStoredRhythm()
        let sessionController = SessionController(clock: TestClock())

        let authorizedCenter = FakeMuteNotificationCentering()
        authorizedCenter.stubbedStatus = .authorized
        let authorizedModel = NotificationSoundSettingsModel.forTesting(enrichmentStore: FakeMuteEnrichmentStoring(), notificationCenter: authorizedCenter)
        await authorizedModel.refresh()
        let authorizedView = NSHostingView(rootView: SettingsView(
            settingsController: SettingsController(loaded: stored), sessionController: sessionController,
            storedRhythmAtLaunch: stored, notificationSoundModel: authorizedModel, worklogModel: nil
        ))
        authorizedView.layout()
        let baseline = authorizedView.fittingSize.height

        let deniedCenter = FakeMuteNotificationCentering()
        deniedCenter.stubbedStatus = .denied
        let deniedModel = NotificationSoundSettingsModel.forTesting(enrichmentStore: FakeMuteEnrichmentStoring(), notificationCenter: deniedCenter)
        await deniedModel.refresh()
        let deniedView = NSHostingView(rootView: SettingsView(
            settingsController: SettingsController(loaded: stored), sessionController: sessionController,
            storedRhythmAtLaunch: stored, notificationSoundModel: deniedModel, worklogModel: nil
        ))
        deniedView.layout()
        let deniedHeight = deniedView.fittingSize.height

        // review round 3, T-F11 / round 4, R4-F5. Round 3 asked this test to assert the guidance
        // STRING renders, not merely that the view got taller. Round 3's fix put that check inside
        // `if deniedFields.contains(where: …)` — a conditional on the very fact it had to assert —
        // so deleting the guidance `Text` outright left the test green (round 4 measured exactly
        // that, substituting three `Divider()`s).
        //
        // The string check is NOT achievable here, and that is now MEASURED rather than assumed.
        // A plain SwiftUI `Text` does not bridge to a discoverable `NSTextField` at all: dumping
        // every `NSTextField` in this form — hosted in a REAL `SettingsWindowController` window,
        // not just an unhosted `NSHostingView` — yields exactly four, the editable rhythm fields
        // ("25", "5", "15", "4"). No `Text` view appears, with or without a window. The same dump
        // found SwiftUI's buttons carry no `title`, `toolTip` or `accessibilityIdentifier` either
        // (see `ViewTreeSearch.swift`). So there is no headless seam for a static label's content.
        //
        // What IS available is the layout delta. Round 4 made it a hardcoded `>= 14` floor and
        // justified it with "the filler views that defeated the old assertion are ~1 pt
        // (`Divider()`)". That arithmetic was WRONG, and round 5 (R5-F3) measured it: the enclosing
        // `VStack(spacing: 4)` charges 4 pt per added row, so three `Divider()`s cost
        // 3×1 + 4×3 ≈ 15 pt, not 3 pt — clearing a 14 pt floor. The exact substitution round 4 ran
        // to demonstrate the bug still passed round 4's own fix.
        //
        // MEASURED THIS ROUND, so the next reader does not re-derive it (all from a real run):
        //   - one caption line, measured standalone:                    13.0 pt
        //   - the same line's contribution inside this form:            17.0 pt  (13 + 4 pt VStack spacing)
        //   - three `Divider()`s substituted for it:                    15.0 pt  (3×1 + 3×4 spacing)
        //   - the accessibility tree of the hosted denied form:         ["25", "5", "15", "4"]
        //     i.e. ONLY the four editable rhythm fields. A static `Text` is invisible to AppKit
        //     accessibility here just as it is to `NSTextField` discovery, so asserting the STRING
        //     is not possible headlessly by either route. That is now measured twice over.
        //
        // Note what those numbers mean: three dividers (15.0) are TALLER than one caption line's own
        // height (13.0). No threshold on the raw line height can separate them — the discriminator
        // is the per-ROW spacing, not the text. So the floor is derived from the runtime-measured
        // line PLUS one row's spacing (`+ 3` = 4 pt spacing less 1 pt rounding tolerance), which
        // keeps the font-metric-drift resistance a hardcoded constant lacks while landing above 15.
        //
        // RESIDUAL, stated rather than hedged: the margin between reject (15.0) and accept (17.0) is
        // 2 pt. This test proves a full row of real text renders in the denied branch and nothing in
        // the authorized one; it does NOT prove WHICH string. If a future OS changes caption metrics
        // enough to close that 2 pt window, this test should be deleted rather than re-tuned a third
        // time — see `sad.md` §11, where the limit is recorded as a known debt.
        let referenceLine = NSHostingView(
            rootView: Text(NotificationSoundSettingsModel.declinedPermissionGuidance).font(.caption)
        )
        referenceLine.layout()
        let oneLineOfGuidance = referenceLine.fittingSize.height

        // `- 1` absorbs sub-point rounding between the standalone measurement and the same text laid
        // out inside the form; it is NOT slack for filler. Measured margin: one caption line is
        // 17.0 pt and the three-Divider substitution 15.0 pt, so the threshold lands at 16.0 and
        // rejects it. Wrapping to two lines in a narrower form only increases the real delta.
        #expect(
            deniedHeight - baseline >= oneLineOfGuidance + 3,
            "the denied branch must grow by a full rendered ROW of guidance text — measured this run: one caption line is \(oneLineOfGuidance) pt standalone, so the threshold is \(oneLineOfGuidance + 3) pt. Three Divider()s measure 15.0 pt and must NOT satisfy this; they DID satisfy round 4's hardcoded 14 pt floor"
        )
    }

    /// Every row is exercised, not just one (review round 4, R4-F8). Round 3's T-F15 asked for
    /// selection by `accessibilityIdentifier` instead of `buttons.suffix(3)[1]`; that was tried and
    /// measured impossible in a headless host — see `ViewTreeSearch.swift` for the dump showing the
    /// three buttons carry no AppKit-visible identity whatsoever.
    ///
    /// Exercising all three positions recovers what the identifier would have bought. The defect
    /// positional selection risks is that the buttons and `model.recentTaskNames` disagree about
    /// order; with one row clicked, any consistent permutation still passes. With EVERY row clicked
    /// and each asserted to remove its OWN name, no permutation but the identity survives.
    @Test(
        "each recent task's real, hosted removal button removes exactly its OWN entry (AC-05)",
        arguments: [
            (index: 0, name: "alpha", remaining: ["beta", "gamma"]),
            (index: 1, name: "beta", remaining: ["alpha", "gamma"]),
            (index: 2, name: "gamma", remaining: ["alpha", "beta"]),
        ]
    )
    func hostedRemovalButtonRemovesExactlyThatEntry(
        index: Int, name: String, remaining: [String]
    ) async throws {
        let stored = makeStoredRhythm()
        let sessionController = SessionController(clock: TestClock())
        let store = FakeHistoryEnrichmentStoring()
        await store.setStubbedNames(["alpha", "beta", "gamma"])
        let model = NotificationSoundSettingsModel.forTesting(enrichmentStore: store)
        await model.refresh()

        let settingsController = SettingsController(loaded: stored)
        let windowController = SettingsWindowController(settingsController: settingsController) {
            AnyView(SettingsView(
                settingsController: settingsController, sessionController: sessionController,
                storedRhythmAtLaunch: stored, notificationSoundModel: model, worklogModel: nil
            ))
        }
        defer { windowController.window?.close() }
        windowController.show()
        let contentView = try #require(windowController.window?.contentView)
        contentView.layoutSubtreeIfNeeded()

        let buttons = findAllButtons(in: contentView)
        // review round 3, T-F15: exact count (matching this suite's own sibling assertions at
        // the base settings form's sibling assertions elsewhere), not `>= 3` — a loose lower bound
        // would not notice an extra or missing button anywhere else in the tree. This configuration
        // renders the three preset buttons + the THREE `.borderless` "×" removal buttons
        // (`RecentTaskHistoryView`, one per `model.recentTaskNames` entry), and between them, on a
        // host where a checkbox `Toggle` is an `NSButton` (`HostedToggleBridging`), three
        // checkboxes: the two rhythm toggles and the ONE mute toggle
        // (`NotificationSoundSectionView`). That is 9 where checkboxes bridge and 6 where they do
        // not — the removal buttons render LAST, after every other button in `body`, either way.
        // `#require` before `removalButtons[index]` below (review round 9, R9-F6 — R7-F8's class).
        let expectedButtonCount = 3 + HostedToggleBridging.checkboxButtons(for: 3) + 3
        try #require(
            buttons.count == expectedButtonCount,
            "sanity: exactly \(expectedButtonCount) buttons must be found in this configuration on this host"
        )

        // The three `.borderless` removal buttons render LAST, after every other button in `body`.
        // Positional selection is forced here (no AppKit-visible per-row identity exists headlessly
        // — see ViewTreeSearch.swift); the parameterization over all three rows is what makes it
        // sound.
        let removalButtons = Array(buttons.suffix(3))
        removalButtons[index].performClick(nil)

        // Bounded poll, not a fixed sleep — the button's action runs in its own Task (review round
        // 4, R4-F9; this test was one of the two measured flaking).
        //
        // Poll on the SECOND assertion's own condition, not the first's (review round 5, R5-F9).
        // Round 4 polled `store.removedNames`, which `FakeHistoryEnrichmentStoring.removeTaskName`
        // appends BEFORE returning — while `model.recentTaskNames` is only assigned two further
        // actor round-trips later, after `removeTaskName`'s own `await refresh()`. So the poll could
        // satisfy itself while the state actually being asserted was still stale: a narrower version
        // of the flake it was introduced to remove. `model.recentTaskNames` settling implies
        // `removedNames` already did, so this waits for both.
        let settled = await eventually { model.recentTaskNames == remaining }
        #expect(
            settled,
            "removing '\(name)' must leave exactly \(remaining) — a row/button order swap would show up here as the wrong survivor (last seen: \(model.recentTaskNames))"
        )
        #expect(
            await store.removedNames == [name],
            "the removal button at position \(index) must remove '\(name)' — its own row's name, not a neighbour's"
        )
    }
}
