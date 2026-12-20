import Foundation
import Observation
import FocusCore

/// The four choices the welcome offers (first-run-onboarding spec AC-01). One value, so the opening
/// snapshot and the values at Start compare choice by choice (ADR-0003).
struct WelcomeChoices: Equatable, Sendable {
    /// The preset the rhythm matches — `nil` when it matches none (a custom rhythm), which a first
    /// launch never has but a welcome opened on other data could.
    var preset: RhythmPreset?
    var showsDockIcon: Bool
    /// On, or waiting for approval — which counts as on, since the Engineer has asked for it
    /// (spec AC-01; app-chrome-settings CONTEXT, "Approval needed").
    var opensAtLogin: Bool
    var usesGlobalShortcuts: Bool
}

/// What did not take effect after Start (spec AC-05, AC-07). Empty when everything did.
struct WelcomeStartOutcome: Equatable, Sendable {
    /// The rhythm could not be saved: the preset runs for this launch only, and the coordinator's
    /// `.settingsWriteFailure` notice says so in the settings window (spec AC-07).
    var rhythmNotSaved = false
    /// Open at login is not as chosen — macOS refused, or waits for approval (spec AC-05).
    var openAtLoginNotInEffect = false
    /// macOS's refusal, in `AppChromeSettingsModel`'s words, for the settings window to show again
    /// once it is open (its `onWillShow` re-reads the login item, which clears the message).
    var loginMessage: String?

    var everythingTookEffect: Bool { !rhythmNotSaved && !openAtLoginNotInEffect }
}

/// How the welcome ended (spec AC-02, AC-03). The presenter writes the welcome record for both.
enum WelcomeEnding: Equatable, Sendable {
    case started(WelcomeStartOutcome)
    /// Skip, Escape or closing the window: nothing applied.
    case skipped
}

/// The owners the settings window already drives (ADR-0003). The welcome applies through them, so
/// each of its choices is "the same setting the settings window shows" by construction rather than
/// by a second copy kept in step.
@MainActor
struct WelcomeOwners {
    /// The rhythm in effect (`lastAppliedSettings`) and, for the session line, the timer state.
    let session: SessionController
    /// The settings window's form over its `SettingsController`: a changed preset is selected here
    /// too, so unsaved rhythm edits in an open window give way to it (spec AC-12).
    let settingsForm: SettingsFormModel
    /// `AppComposition.settingsCommit`: the write through the coordinator — the only path to the
    /// store — then the rhythm on the engine, under next-segment application.
    let commitRhythm: (AppSettings) async -> Bool
    let appChrome: AppChromeSettingsModel
    let shortcuts: GlobalShortcutsSettingsModel
}

/// The welcome's model (first-run-onboarding ADR-0003): a snapshot of what is in effect when it
/// opens, the Engineer's choices, and one ending — Start applies exactly the choices whose value
/// differs from the snapshot; Skip applies nothing.
///
/// The snapshot is taken once and never follows a change made in the settings window while the
/// welcome is open (spec AC-12), so a choice the Engineer did not touch here is never written back
/// over one they made there.
@MainActor
@Observable
final class WelcomeModel {
    /// What was in effect when the welcome opened.
    let opening: WelcomeChoices
    /// What macOS reported for open at login when the welcome opened, so the row can name approval
    /// needed as such. Not re-read while the welcome is open (spec AC-05).
    let openingLoginState: LoginItemState
    /// The Engineer's choices so far — the view binds to these.
    var choices: WelcomeChoices

    /// Called once, with how the welcome ended. Set by the presenter.
    @ObservationIgnored var onEnd: ((WelcomeEnding) -> Void)?

    @ObservationIgnored private let owners: WelcomeOwners
    /// Set by the first ending; a later Start or Skip — the window closing after Start, a second
    /// Return — does nothing, so the welcome applies and reports at most once.
    @ObservationIgnored private var hasEnded = false

    init(owners: WelcomeOwners) {
        self.owners = owners
        // Read from macOS now: the settings window's last reading may be from before.
        owners.appChrome.refreshLoginItem()
        openingLoginState = owners.appChrome.loginItemState
        let snapshot = WelcomeChoices(
            preset: Self.preset(matching: Self.rhythmInEffect(owners.session)),
            showsDockIcon: owners.appChrome.dockIconVisible,
            opensAtLogin: openingLoginState != .off,
            usesGlobalShortcuts: owners.shortcuts.isOn
        )
        opening = snapshot
        choices = snapshot
    }

    /// Applies each changed choice, then ends the welcome as started with what did not take effect.
    ///
    /// The synchronous choices go first, so the Dock icon and the shortcuts are in effect before the
    /// rhythm's write is awaited (spec §6, "Start applied").
    func start() async {
        guard !hasEnded else { return }
        hasEnded = true
        let chosen = choices
        var outcome = WelcomeStartOutcome()
        if chosen.showsDockIcon != opening.showsDockIcon {
            owners.appChrome.setDockIconVisible(chosen.showsDockIcon)
        }
        if chosen.usesGlobalShortcuts != opening.usesGlobalShortcuts {
            owners.shortcuts.setOn(chosen.usesGlobalShortcuts)
        }
        if chosen.preset != opening.preset, let preset = chosen.preset {
            outcome.rhythmNotSaved = !(await commit(preset))
        }
        onEnd?(.started(outcome))
    }

    /// Skip, Escape or closing the window: nothing is applied and macOS is asked nothing.
    func skip() {
        guard !hasEnded else { return }
        hasEnded = true
        onEnd?(.skipped)
    }

    // MARK: Private

    /// The preset's four numbers over the behaviour toggles in effect (spec AC-02). Selected in the
    /// settings form first, so an open settings window shows the preset and its later save keeps it
    /// instead of writing unsaved edits back over it (spec AC-12); its other staged edits stay.
    private func commit(_ preset: RhythmPreset) async -> Bool {
        let base = Self.rhythmInEffect(owners.session)
        owners.settingsForm.selectPreset(preset)
        return await owners.commitRhythm(AppSettings(
            focusDuration: preset.focusDuration,
            shortBreakDuration: preset.shortBreakDuration,
            longBreakDuration: preset.longBreakDuration,
            focusesBeforeLongBreak: preset.focusesBeforeLongBreak,
            overtimeEnabled: base.overtimeEnabled,
            autoStartEnabled: base.autoStartEnabled
        ))
    }

    /// The rhythm the engine runs on — Deep Work's defaults before any was committed, as
    /// `SessionController.start` assumes.
    private static func rhythmInEffect(_ session: SessionController) -> AppSettings {
        session.lastAppliedSettings ?? .mvpDefaults(focusDuration: RhythmPreset.deepWork.focusDuration)
    }

    private static func preset(matching settings: AppSettings) -> RhythmPreset? {
        let rhythm = ActiveRhythm(
            focusDuration: settings.focusDuration, shortBreakDuration: settings.shortBreakDuration,
            longBreakDuration: settings.longBreakDuration, focusesBeforeLongBreak: settings.focusesBeforeLongBreak)
        if case .preset(let preset) = rhythm { return preset }
        return nil
    }
}
