import SwiftUI
import FocusCore

/// The testable seam behind `SettingsView` (mirrors `FocusPickerModel`'s role behind
/// `FocusPickerView`): holds each duration/threshold field's text + inline error, and commits a
/// field into `SettingsController` only once it passes the AC-03/AC-04 floor rule — an invalid
/// keystroke never reaches the staged rhythm.
@MainActor
@Observable
final class SettingsFormModel {
    let controller: SettingsController

    var focusText: String
    var shortBreakText: String
    var longBreakText: String
    var thresholdText: String

    private(set) var focusError: String?
    private(set) var shortBreakError: String?
    private(set) var longBreakError: String?
    private(set) var thresholdError: String?

    var activeRhythm: ActiveRhythm { controller.activeRhythm }

    init(controller: SettingsController) {
        self.controller = controller
        focusText = Self.minutesText(controller.focusDuration)
        shortBreakText = Self.minutesText(controller.shortBreakDuration)
        longBreakText = Self.minutesText(controller.longBreakDuration)
        thresholdText = String(controller.focusesBeforeLongBreak)
    }

    func commitFocusText() {
        switch RhythmDurationValidator.validate(focusText) {
        case .valid(let duration): focusError = nil; controller.setFocusDuration(duration)
        case .invalid(let message): focusError = message
        }
    }

    func commitShortBreakText() {
        switch RhythmDurationValidator.validate(shortBreakText) {
        case .valid(let duration): shortBreakError = nil; controller.setShortBreakDuration(duration)
        case .invalid(let message): shortBreakError = message
        }
    }

    func commitLongBreakText() {
        switch RhythmDurationValidator.validate(longBreakText) {
        case .valid(let duration): longBreakError = nil; controller.setLongBreakDuration(duration)
        case .invalid(let message): longBreakError = message
        }
    }

    func commitThresholdText() {
        switch LongBreakThresholdValidator.validate(thresholdText) {
        case .valid(let value): thresholdError = nil; controller.setFocusesBeforeLongBreak(value)
        case .invalid(let message): thresholdError = message
        }
    }

    /// AC-01/AC-05: adopts the preset immediately and refreshes the displayed text to match —
    /// otherwise a stale field would still show the pre-preset number until next edited.
    func selectPreset(_ preset: RhythmPreset) {
        controller.selectPreset(preset)
        syncTextFromController()
    }

    func setOvertimeEnabled(_ isEnabled: Bool) { controller.setOvertimeEnabled(isEnabled) }
    func setAutoStartEnabled(_ isEnabled: Bool) { controller.setAutoStartEnabled(isEnabled) }

    private func syncTextFromController() {
        focusText = Self.minutesText(controller.focusDuration)
        shortBreakText = Self.minutesText(controller.shortBreakDuration)
        longBreakText = Self.minutesText(controller.longBreakDuration)
        thresholdText = String(controller.focusesBeforeLongBreak)
        focusError = nil
        shortBreakError = nil
        longBreakError = nil
        thresholdError = nil
    }

    private static func minutesText(_ duration: Duration) -> String {
        let totalSeconds = Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
        let minutes = totalSeconds / 60
        if minutes == minutes.rounded() { return String(Int(minutes)) }
        return String(format: "%.2f", minutes)
    }
}

/// AC-06/AC-07's timing copy — two distinct messages so the settings window never repeats
/// next-segment wording for the auto-start case (CONTEXT.md "Next-segment application").
enum SettingsTimingNoteFormatter {
    static let nextSegmentNote = "This will apply from your next focus or break."
    static let nextBoundaryNote = "This will apply once the current session next carries itself into the following segment."
}

extension RestoredRhythmField {
    /// AC-09's per-field copy for "which of the restored session's values differ from the stored
    /// rhythm" — UI-layer text, kept beside `NoticeBannerView.text(for:)`'s equivalent role.
    var displayName: String {
        switch self {
        case .focusDuration: return "focus length"
        case .shortBreakDuration: return "short break"
        case .longBreakDuration: return "long break"
        case .focusesBeforeLongBreak: return "focuses before a long break"
        case .overtimeEnabled: return "overtime"
        }
    }
}

/// The settings window's content (T13, AC-01/03/04/05/06/07/09): preset picker, rhythm fields,
/// the two behaviour toggles, and the timing/restored-diff notes. Reuses `ControlsView`/
/// `FocusPickerView`'s existing SwiftUI style (bordered buttons, rounded-border fields, `.caption`
/// error text) — no new design system (architecture-map.md §Frontend).
struct SettingsView: View {
    @State private var model: SettingsFormModel
    let sessionController: SessionController
    /// Fallback only, used before `sessionController.lastAppliedSettings` is ever set (it never
    /// actually is by the time this view can render — launch always seeds it first — but this
    /// keeps the comparison total). The live comparison target is
    /// `sessionController.lastAppliedSettings`, the current stored/committed rhythm — comparing
    /// against a value captured once at launch went stale the moment any edit committed in the
    /// same run (review 2026-08-22, F3).
    let storedRhythmAtLaunch: AppSettings
    /// Renders the pending notice inline (review round 3, H15) — AC-10's "tells the Engineer
    /// plainly" needs to fire at the moment a settings write fails, not whenever the popover next
    /// happens to open. `nil` by default so tests that don't exercise the write path need no stub.
    let persistence: SessionPersistenceCoordinator?

    init(
        settingsController: SettingsController, sessionController: SessionController,
        storedRhythmAtLaunch: AppSettings, persistence: SessionPersistenceCoordinator? = nil
    ) {
        self.init(
            model: SettingsFormModel(controller: settingsController),
            sessionController: sessionController, storedRhythmAtLaunch: storedRhythmAtLaunch, persistence: persistence
        )
    }

    /// Test-only seam (review round 3, H9): the production initializer above always builds a
    /// FRESH `SettingsFormModel` internally, with no way for a test to reach in and drive a
    /// specific `focusText`/error state through the view's OWN model — the same gap
    /// `FocusPickerModel`/`FocusPickerView` already has, which is why neither view's rendering has
    /// ever been exercised end-to-end. This overload lets a test inject an already-erred model so
    /// the inline-error `Text` in `durationField` can be proven to actually render.
    init(
        model: SettingsFormModel, sessionController: SessionController,
        storedRhythmAtLaunch: AppSettings, persistence: SessionPersistenceCoordinator? = nil
    ) {
        _model = State(initialValue: model)
        self.sessionController = sessionController
        self.storedRhythmAtLaunch = storedRhythmAtLaunch
        self.persistence = persistence
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Settings")
                .font(.headline)

            if let persistence, let notice = persistence.pendingNotice, Self.isSettingsRelated(notice) {
                NoticeBannerView(notice: notice) {
                    Task { await persistence.dismissNotice() }
                }
            }

            presetPicker

            durationField("Focus (minutes)", text: $model.focusText, error: model.focusError, onCommit: model.commitFocusText)
            durationField("Short break (minutes)", text: $model.shortBreakText, error: model.shortBreakError, onCommit: model.commitShortBreakText)
            durationField("Long break (minutes)", text: $model.longBreakText, error: model.longBreakError, onCommit: model.commitLongBreakText)
            durationField("Focuses before long break", text: $model.thresholdText, error: model.thresholdError, onCommit: model.commitThresholdText)

            Toggle("Overtime", isOn: Binding(
                get: { model.controller.overtimeEnabled },
                set: { model.setOvertimeEnabled($0) }
            ))
            Toggle("Auto-start next segment", isOn: Binding(
                get: { model.controller.autoStartEnabled },
                set: { model.setAutoStartEnabled($0) }
            ))

            timingNotes
            restoredDifferencesNote
        }
        .padding(12)
    }

    private var presetPicker: some View {
        HStack {
            ForEach(RhythmPreset.allCases, id: \.self) { preset in
                Button(preset.displayName) { model.selectPreset(preset) }
                    .buttonStyle(.bordered)
            }
            Spacer()
            Text(activeRhythmLabel)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var activeRhythmLabel: String {
        switch model.activeRhythm {
        case .preset(let preset): return preset.displayName
        case .custom: return "Custom"
        }
    }

    /// Filters `persistence.pendingNotice` to the settings-specific kinds (review round 4, F15):
    /// unfiltered, this window could render a session-scoped notice (`.restoreBanner`,
    /// `.damagedHistory`, `.historyUnavailable`, …) that belongs on the popover, about a surface
    /// this window has nothing to do with — and, combined with F1's fix, a store that keeps
    /// throwing could leave the window both refusing to close AND showing the wrong notice, never
    /// the AC-10 settings-failure message the Engineer actually needs here.
    private static func isSettingsRelated(_ notice: PendingNotice) -> Bool {
        switch notice {
        case .settingsWriteFailure, .corruptedSettings, .settingsUnreadable: return true
        case .restoreBanner, .unrestorableState, .damagedHistory, .writeFailure, .historyUnavailable: return false
        }
    }

    @ViewBuilder
    private func durationField(_ label: String, text: Binding<String>, error: String?, onCommit: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(label)
                // A placeholder + `.accessibilityLabel` (review round 2, G8): an empty-placeholder
                // field has no accessible name at all, unlike the `FocusPickerView` style this view's
                // own doc comment claims to reuse ("Task (optional)", "Custom minutes") — and spec
                // §6's still-`unmeasured` VoiceOver row can't even pass a future manual check without
                // one.
                TextField(label, text: text, onCommit: onCommit)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 80)
                    .accessibilityLabel(label)
            }
            if let error {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
    }

    /// ORs the committed-based property with the staged-candidate one (review round 3, H5): the
    /// committed one keeps reporting a change still pending from an EARLIER commit even after the
    /// window is closed and reopened untouched; the staged one adds the live preview of an edit
    /// made in THIS open window, before `commitOnClose` ever fires — without it, `onCommit` firing
    /// exactly once meant the note could never appear while the Engineer was still editing,
    /// defeating AC-06/AC-07's whole point of stating the timing at the moment it matters.
    @ViewBuilder
    private var timingNotes: some View {
        let staged = model.controller.stagedSettings
        if sessionController.hasPendingSegmentRhythmChange || sessionController.hasPendingSegmentRhythmChange(against: staged) {
            Text(SettingsTimingNoteFormatter.nextSegmentNote)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        if sessionController.hasPendingAutoStartChange || sessionController.hasPendingAutoStartChange(against: staged.autoStartEnabled) {
            Text(SettingsTimingNoteFormatter.nextBoundaryNote)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var restoredDifferencesNote: some View {
        let currentStoredRhythm = sessionController.lastAppliedSettings ?? storedRhythmAtLaunch
        let diffs = sessionController.restoredValuesDiffering(fromStoredRhythm: currentStoredRhythm)
        if !diffs.isEmpty {
            let names = RestoredRhythmField.allCases.filter(diffs.contains).map(\.displayName).joined(separator: ", ")
            Text("This session is running on its own \(names) — set before your rhythm last changed.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
