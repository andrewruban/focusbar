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

/// What the welcome's notifications row asks (ADR-0005) — `NotificationManager` in the app, a fake
/// in tests. A protocol so the row's tests need no notification centre.
@MainActor
protocol WelcomeNotificationAsking: AnyObject {
    func permissionState() async -> NotificationPermissionState
    func requestPermissionFromWelcome() async -> NotificationPermissionState
}

extension NotificationManager: WelcomeNotificationAsking {}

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
    let notifications: any WelcomeNotificationAsking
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
    /// macOS's answer for notifications, `nil` until `loadNotificationState()` has read it.
    private(set) var notificationState: NotificationPermissionState?

    /// Called once, with how the welcome ended. Set by the presenter.
    @ObservationIgnored var onEnd: ((WelcomeEnding) -> Void)?

    @ObservationIgnored private let owners: WelcomeOwners
    /// The notifications row's write order. The row has two writers that each assign after an
    /// `await` — a re-read when the window becomes key and the button's request — so a read begun
    /// before the Engineer answered macOS could land after the answer and bring the button back
    /// (review 2026-12-20, N1), and of two overlapping reads the older could land last (N3). Each
    /// read takes a ticket when it starts and the answer one when it arrives; a write whose ticket is
    /// not newer than the last written is dropped, so the newest information wins whatever order the
    /// `await`s return in.
    @ObservationIgnored private var notificationTickets = 0
    @ObservationIgnored private var writtenNotificationTicket = 0
    /// Set while the button's request waits for macOS's answer (`allowNotifications()`).
    @ObservationIgnored private var isRequestingNotifications = false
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

    /// Whether the line "a new preset applies from the next segment" shows next to the presets
    /// (spec AC-09). Reads the controller's observable state, so a view showing it follows the timer.
    var showsNextSegmentLine: Bool { Self.showsNextSegmentLine(for: owners.session.state) }

    /// A session in progress — a focus, overtime, a break or a paused segment — and not resting
    /// between segments or idle, where a new preset applies to the very next start anyway.
    static func showsNextSegmentLine(for state: TimerState) -> Bool {
        switch state {
        case .focus, .overtime, .breakRunning, .paused: return true
        case .idle, .awaitingNext: return false
        }
    }

    /// Both shortcuts as the settings section lists them — action, combination in the current
    /// layout, and why one is unavailable (spec AC-11, global-hotkeys AC-07). With the welcome's
    /// switch turned off no row gives a reason: turning it off is what Start would apply, and a
    /// combination FocusBar is about to release is not "unavailable".
    var shortcutRows: [GlobalShortcutsSettingsModel.Row] {
        let rows = owners.shortcuts.rows
        guard !choices.usesGlobalShortcuts else { return rows }
        return rows.map { .init(shortcut: $0.shortcut, action: $0.action, combination: $0.combination, status: nil) }
    }

    /// The row offers its button only while macOS has not been asked (spec AC-04).
    var offersNotificationButton: Bool { notificationState == .notAsked }

    /// Reads macOS's answer for the row. Never asks. Numbered when it starts, so it lands only if
    /// nothing newer — a read started after it, or the button's answer — has landed first
    /// (`writeNotificationState`).
    func loadNotificationState() async {
        let ticket = takeNotificationTicket()
        let state = await owners.notifications.permissionState()
        writeNotificationState(state, ticket: ticket)
    }

    /// The row's button: asks macOS through the launch's one-shot (ADR-0005), then shows its answer.
    /// Does nothing once macOS has an answer, so FocusBar never asks again by itself, nor while its
    /// own request is waiting for the Engineer — a second press would find the one-shot spent and
    /// could land "not asked" just after the answer (review 2026-12-20, round 4). The answer is
    /// numbered when it arrives, so it is newer than every read begun before the Engineer answered.
    func allowNotifications() async {
        guard notificationState == .notAsked, !isRequestingNotifications else { return }
        isRequestingNotifications = true
        defer { isRequestingNotifications = false }
        let answer = await owners.notifications.requestPermissionFromWelcome()
        writeNotificationState(answer, ticket: takeNotificationTicket())
    }

    private func takeNotificationTicket() -> Int {
        notificationTickets += 1
        return notificationTickets
    }

    /// Writes the row only if `ticket` is newer than the last one written.
    private func writeNotificationState(_ state: NotificationPermissionState, ticket: Int) {
        guard ticket > writtenNotificationTicket else { return }
        writtenNotificationTicket = ticket
        notificationState = state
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
        if chosen.opensAtLogin != opening.opensAtLogin {
            applyOpenAtLogin(chosen.opensAtLogin, to: &outcome)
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

    /// Asks macOS only when the switch differs from the state it reports now, as well as from the
    /// opening one — so a change made in System Settings while the welcome was open is never undone
    /// (spec AC-05). Not in effect unless macOS then reports exactly the chosen state: waiting for
    /// approval counts as on for the switch, but is not yet the on the Engineer chose, so the
    /// settings window opens to say where to allow it.
    private func applyOpenAtLogin(_ on: Bool, to outcome: inout WelcomeStartOutcome) {
        owners.appChrome.refreshLoginItem()
        if on != (owners.appChrome.loginItemState != .off) {
            owners.appChrome.setOpenAtLogin(on)
            outcome.loginMessage = owners.appChrome.loginItemMessage
        }
        outcome.openAtLoginNotInEffect = owners.appChrome.loginItemState != (on ? .on : .off)
    }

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
