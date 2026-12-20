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
        focusText = RhythmDurationValidator.minutesText(controller.focusDuration)
        shortBreakText = RhythmDurationValidator.minutesText(controller.shortBreakDuration)
        longBreakText = RhythmDurationValidator.minutesText(controller.longBreakDuration)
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
        case .valid(let value):
            thresholdError = nil
            controller.setFocusesBeforeLongBreak(value)
            // Resyncs the displayed text to the accepted VALUE, not the raw typed spelling
            // (review round 11, R11-12): R10-1 widened acceptance to whole numbers spelled in a
            // way `Int.init(String)` doesn't parse (`"1e3"` commits as `1000`) — without this, the
            // field kept showing the raw `"1e3"` after a successful commit, diverging from what
            // was actually staged.
            thresholdText = String(value)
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

    /// Resyncs every field's displayed text (and clears any stale inline error) from the
    /// controller's current values — exposed non-private (round 6, RD6-11) so
    /// `SettingsWindowController` can call it when the singleton window is brought back forward
    /// rather than recreated, so a rejected value left in a field from a PRIOR visit does not keep
    /// showing (with its error) on the next one, even though the stored rhythm itself was never
    /// touched by that rejected entry.
    func resyncFromController() { syncTextFromController() }

    private func syncTextFromController() {
        focusText = RhythmDurationValidator.minutesText(controller.focusDuration)
        shortBreakText = RhythmDurationValidator.minutesText(controller.shortBreakDuration)
        longBreakText = RhythmDurationValidator.minutesText(controller.longBreakDuration)
        thresholdText = String(controller.focusesBeforeLongBreak)
        focusError = nil
        shortBreakError = nil
        longBreakError = nil
        thresholdError = nil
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
    /// happens to open. Optional because `wirePersistence` captures its coordinator weakly; required
    /// (not defaulted) on the production `init(model:...)` — see that initializer's doc (R8-F1).
    let persistence: SessionPersistenceCoordinator?
    /// The "Notifications & Sound" section's seam (T11/T12): `NotificationSoundSectionView` and
    /// `RecentTaskHistoryView` render only when this is non-`nil`. Required on the production
    /// `init(model:...)`; the test convenience initializer still defaults it to `nil`.
    var notificationSoundModel: NotificationSoundSettingsModel?
    /// The "Worklog" section's seam (today-worklog T13): `WorklogSectionView` renders only when this
    /// is non-`nil`. Required on the production `init(model:...)`, for the reason that initializer's
    /// doc gives for the two above; the test convenience initializer defaults it to `nil`.
    var worklogModel: WorklogSettingsModel?
    /// The "App" section's seam (app-chrome-settings T12): `AppChromeSectionView` renders only when
    /// this is non-`nil`. Required on the production `init(model:...)`, for the reason that
    /// initializer's doc gives; the test convenience initializer defaults it to `nil`.
    var appChrome: AppChromeSection?
    /// The "Global shortcuts" section's seam (global-hotkeys T10): `GlobalShortcutsSectionView`
    /// renders only when this is non-`nil`. Required on the production `init(model:...)`, for the
    /// reason that initializer's doc gives; the test convenience initializer defaults it to `nil`.
    var globalShortcuts: GlobalShortcutsSettingsModel?

    /// Convenience wrapper that builds a FRESH `SettingsFormModel` internally (review round 3, H9)
    /// — used by tests that don't need to drive a specific `focusText`/error state through the
    /// view's own model. NOT the production initializer (doc corrected, review round 7, R7-9): a
    /// fresh model built here would be a DIFFERENT instance than the one `SettingsWindowController`'s
    /// `resyncContent` hook reaches into on a later `show()` (round 6, RD6-11) — production must
    /// keep using `init(model:...)` below, constructing its `SettingsFormModel` once, outside this
    /// view, so `resyncContent` can revisit the SAME instance.
    init(
        settingsController: SettingsController, sessionController: SessionController,
        storedRhythmAtLaunch: AppSettings, persistence: SessionPersistenceCoordinator? = nil,
        notificationSoundModel: NotificationSoundSettingsModel? = nil,
        worklogModel: WorklogSettingsModel? = nil,
        appChrome: AppChromeSection? = nil,
        globalShortcuts: GlobalShortcutsSettingsModel? = nil
    ) {
        self.init(
            model: SettingsFormModel(controller: settingsController),
            sessionController: sessionController, storedRhythmAtLaunch: storedRhythmAtLaunch, persistence: persistence,
            notificationSoundModel: notificationSoundModel, worklogModel: worklogModel, appChrome: appChrome,
            globalShortcuts: globalShortcuts
        )
    }

    /// The production initializer (doc corrected, review round 7, R7-9 — previously labeled
    /// "test-only", the reverse of its real role since round 6's RD6-11 fix): `FocusBarApp.swift`'s
    /// `wirePersistence` constructs ONE `SettingsFormModel` outside this view and passes it in here,
    /// so `SettingsWindowController.resyncContent` can reach back into that SAME instance on a later
    /// `show()` and resync stale field text/errors left from a prior visit. It is also what lets a
    /// test inject an already-erred model so the inline-error `Text` in `durationField` can be
    /// proven to actually render — the same seam, used both ways.
    ///
    /// `persistence` and `notificationSoundModel` have NO defaults here (review round 8, R8-F1). Both
    /// did, and `wirePersistence`'s window-content closure is their only production supplier, so
    /// dropping either argument there compiled with the full bundle green (mutations B8, B9, executed
    /// round 8): the settings notice banner (AC-10), or the whole Notifications & Sound section —
    /// declined-permission guidance (AC-10), the mute toggle (AC-11), history removal (AC-05) —
    /// silently gone. A test that wants neither passes `nil` for each, visibly, at its call site.
    init(
        model: SettingsFormModel, sessionController: SessionController,
        storedRhythmAtLaunch: AppSettings, persistence: SessionPersistenceCoordinator?,
        notificationSoundModel: NotificationSoundSettingsModel?,
        worklogModel: WorklogSettingsModel?,
        appChrome: AppChromeSection?,
        globalShortcuts: GlobalShortcutsSettingsModel?
    ) {
        _model = State(initialValue: model)
        self.sessionController = sessionController
        self.storedRhythmAtLaunch = storedRhythmAtLaunch
        self.persistence = persistence
        self.notificationSoundModel = notificationSoundModel
        self.worklogModel = worklogModel
        self.appChrome = appChrome
        self.globalShortcuts = globalShortcuts
    }

    /// The window's own heading (review round 10, R10 minors — B2): a named constant, not an
    /// inline literal in `body`, so a test can pin the exact string rather than only its rendered
    /// height — the same treatment R9-9 already gave the window title and the ⌘, menu item title.
    static let headingText = "Settings"
    static let focusFieldLabel = "Focus (minutes)"
    static let shortBreakFieldLabel = "Short break (minutes)"
    static let longBreakFieldLabel = "Long break (minutes)"
    static let thresholdFieldLabel = "Focuses before long break"
    static let overtimeToggleLabel = "Overtime"
    static let autoStartToggleLabel = "Auto-start next segment"

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(Self.headingText)
                .font(.headline)

            if let persistence, let notice = persistence.pendingSettingsNotice {
                NoticeBannerView(notice: notice, onDismiss: dismissSettingsNoticeAction(notice, persistence: persistence))
            }

            presetPicker

            durationField(Self.focusFieldLabel, text: $model.focusText, error: model.focusError, onCommit: model.commitFocusText)
            durationField(Self.shortBreakFieldLabel, text: $model.shortBreakText, error: model.shortBreakError, onCommit: model.commitShortBreakText)
            durationField(Self.longBreakFieldLabel, text: $model.longBreakText, error: model.longBreakError, onCommit: model.commitLongBreakText)
            durationField(Self.thresholdFieldLabel, text: $model.thresholdText, error: model.thresholdError, onCommit: model.commitThresholdText)

            Toggle(Self.overtimeToggleLabel, isOn: overtimeBinding)
            Toggle(Self.autoStartToggleLabel, isOn: autoStartBinding)

            ForEach(timingNoteTexts, id: \.self) { text in
                Text(text)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let restoredDifferencesText {
                Text(restoredDifferencesText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if let notificationSoundModel {
                Divider()
                NotificationSoundSectionView(model: notificationSoundModel)
                RecentTaskHistoryView(model: notificationSoundModel)
            }
            if let worklogModel {
                Divider()
                WorklogSectionView(model: worklogModel)
            }
            if let globalShortcuts {
                Divider()
                GlobalShortcutsSectionView(model: globalShortcuts)
            }
            if let appChrome {
                Divider()
                AppChromeSectionView(section: appChrome)
            }
        }
        .padding(12)
        .task {
            await notificationSoundModel?.refresh()
            await worklogModel?.refresh()
        }
    }

    private var presetPicker: some View {
        HStack {
            ForEach(RhythmPreset.allCases, id: \.self) { preset in
                // `.borderless` (review round 14, R14-4), not `.bordered`: matches
                // `PopoverView`'s already-shipped "Settings…" button, and — unlike `.bordered`,
                // confirmed NOT to materialize as a real `NSButton` in this headless test host —
                // bridges to one, closing a render-site gap stage-1 traceability found: the whole
                // gate stayed green with `action: {}` here, since every existing test drove
                // `presetAction(_:)`'s closure directly rather than observing the RENDERED
                // button. `presetActionRealHostedButtonClickAdoptsThePreset` below now drives a
                // real `performClick(nil)` the same way `popoverRenderedSettingsButtonOpensTheReal
                // Window` already does for the popover's own `.borderless` button.
                Button(preset.displayName, action: presetAction(preset))
                    .buttonStyle(.borderless)
            }
            Spacer()
            Text(activeRhythmLabel)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    /// Exposed as a directly-callable, non-private closure — mirrors `PopoverView.focusPicker`
    /// (review round 5, NEW-1a) — so a test can call `sut.presetAction(.classic)()` directly
    /// without going through SwiftUI's rendering pipeline at all.
    ///
    /// Corrected (review round 14, R14-4, stage-1 traceability): the doc here previously claimed
    /// that calling this closure directly "closes" the render-site gap — it does not, and never
    /// did. `sut.presetAction(.classic)()` proves this FUNCTION returns a working closure; it says
    /// nothing about whether `body`'s own `Button(preset.displayName, action: presetAction(preset))`
    /// still passes that closure to the RENDERED button — a mutation to `action: {}` right there
    /// left the whole gate green, since no test observed the rendered button, only this closure in
    /// isolation. `presetActionRealHostedButtonClickAdoptsThePreset` (`SettingsViewTests.swift`)
    /// closes that for real, via an actual `performClick(nil)` on the real, hosted `NSButton`.
    func presetAction(_ preset: RhythmPreset) -> () -> Void {
        { model.selectPreset(preset) }
    }

    /// Non-private (review round 5, NEW-1a) so a test can assert the actual STRING rendered, not
    /// merely that `body`'s compile-time type mentions `ActiveRhythm` — a mutation hardcoding
    /// "Custom" here previously left every existing test green.
    var activeRhythmLabel: String {
        switch model.activeRhythm {
        case .preset(let preset): return preset.displayName
        case .custom: return "Custom"
        }
    }

    /// The settings window's notice-dismiss action, exposed non-private (round 6, RD6-C) so a test
    /// can invoke the EXACT closure `body` hands to `NoticeBannerView` — proving it dismisses BY
    /// VALUE, through the parameterized `dismissNotice(_:)`, not the no-argument
    /// `dismissNotice()` that clears whatever `pendingNotice` (the GLOBALLY-ranked notice) happens
    /// to be. Reverting to the no-argument form would silently clear the wrong notice whenever a
    /// higher-priority session notice is also pending (review round 5, NEW-1b's dismiss half).
    func dismissSettingsNoticeAction(_ notice: PendingNotice, persistence: SessionPersistenceCoordinator) -> () -> Void {
        { Task { await persistence.dismissNotice(notice) } }
    }

    /// The overtime toggle's `Binding`, exposed non-private (review round 5, NEW-1a) so a test can
    /// exercise BOTH directions through the exact closures `body` binds to the `Toggle` — reading
    /// `.wrappedValue` proves the getter reflects `model.controller.overtimeEnabled`, and setting it
    /// proves the setter reaches `model.setOvertimeEnabled`. Neither direction was previously
    /// provable without a live click, which this headless test target cannot simulate for a
    /// `.bordered`/default-styled control.
    var overtimeBinding: Binding<Bool> {
        Binding(
            get: { model.controller.overtimeEnabled },
            set: { model.setOvertimeEnabled($0) }
        )
    }

    /// The auto-start toggle's `Binding` — the same seam as `overtimeBinding` above, for the other
    /// toggle (review round 5, NEW-1a).
    var autoStartBinding: Binding<Bool> {
        Binding(
            get: { model.controller.autoStartEnabled },
            set: { model.setAutoStartEnabled($0) }
        )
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

    /// The exact strings `body` renders as timing notes, in render order — non-private (review
    /// round 5, NEW-1a) so a test can assert the ACTUAL wording, not just that some `Text` grew the
    /// view's height. A mutation swapping the auto-start branch to `nextSegmentNote` (repeating
    /// AC-06's wording instead of AC-07's own) previously left every existing height-based test
    /// green, since both notes are the same font/size.
    ///
    /// ORs the committed-based property with the staged-candidate one (review round 3, H5): the
    /// committed one keeps reporting a change still pending from an EARLIER commit even after the
    /// window is closed and reopened untouched; the staged one adds the live preview of an edit
    /// made in THIS open window, before `commitOnClose` ever fires — without it, `onCommit` firing
    /// exactly once meant the note could never appear while the Engineer was still editing,
    /// defeating AC-06/AC-07's whole point of stating the timing at the moment it matters. Also
    /// closes AC-06's reopened-after-commit gap (review round 5, NEW-1a): a mutation dropping the
    /// committed-side disjuncts previously left the gate green because no test drove that OR's
    /// left-hand side in isolation from the staged one — this single computed property is the one
    /// place both disjuncts are evaluated, so a test asserting on ITS output (rather than a
    /// rendered height) catches either half being deleted.
    var timingNoteTexts: [String] {
        var notes: [String] = []
        let staged = model.controller.stagedSettings
        if sessionController.hasPendingSegmentRhythmChange || sessionController.hasPendingSegmentRhythmChange(against: staged) {
            notes.append(SettingsTimingNoteFormatter.nextSegmentNote)
        }
        if sessionController.hasPendingAutoStartChange || sessionController.hasPendingAutoStartChange(against: staged.autoStartEnabled) {
            notes.append(SettingsTimingNoteFormatter.nextBoundaryNote)
        }
        return notes
    }

    /// The exact string `body` renders for AC-09's restored-differences note, or `nil` — non-private
    /// (review round 5, NEW-1a) for the same reason as `timingNoteTexts` above.
    var restoredDifferencesText: String? {
        let currentStoredRhythm = sessionController.lastAppliedSettings ?? storedRhythmAtLaunch
        let diffs = sessionController.restoredValuesDiffering(fromStoredRhythm: currentStoredRhythm)
        guard !diffs.isEmpty else { return nil }
        let names = RestoredRhythmField.allCases.filter(diffs.contains).map(\.displayName).joined(separator: ", ")
        return "This session is running on its own \(names) — set before your rhythm last changed."
    }
}
