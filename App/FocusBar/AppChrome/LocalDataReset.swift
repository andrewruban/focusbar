import Foundation
import Observation
import FocusCore
import FocusData

/// "Reset local data" (spec US-04): the one owner of the order fixed by ADR-0003 and of the
/// first-launch re-seed list fixed by ADR-0004. The settings window asks it twice — `request()`
/// before showing the confirmation, `confirm()` once the Engineer confirms — and shows whatever
/// outcome it returns; it never touches the store, the preferences or the login item itself.
@MainActor
@Observable
final class LocalDataReset {

    /// Why a reset was refused. Every refusal leaves everything as it was.
    enum Refusal: Equatable {
        /// A focus, overtime, a break or a paused segment (spec AC-11, AC-12). Resting between
        /// segments and idle are not a session in progress.
        case sessionInProgress
        /// The stored data could not be opened this launch (spec AC-14).
        case storedDataUnreachable
        /// The launch restore has not finished, so the store may not yet hold what it will.
        case restoreUnfinished
        /// The counts the confirmation must name could not be read.
        case countsUnreadable
        /// A reset is already running.
        case resetInProgress
    }

    enum RequestOutcome: Equatable {
        case refused(Refusal)
        /// Ask the Engineer, naming these counts (spec AC-09).
        case confirm(LocalDataCounts)
    }

    enum ConfirmOutcome: Equatable {
        case refused(Refusal)
        /// The store could not be emptied; nothing changed (spec AC-13).
        case failed
        case done
        /// The reset stands, but macOS did not turn open at login off (spec AC-16).
        case doneButOpenAtLoginStillOn
    }

    /// The live owners of state that ADR-0004 re-seeds in place. One list, so a new owner is added
    /// here once rather than threaded through the sequence; every member is non-optional so a
    /// missing one is a compile error, not a stale value on screen.
    struct FirstLaunchOwners {
        let settingsController: SettingsController
        let settingsForm: SettingsFormModel
        let sound: NotificationSoundSettingsModel
        let worklog: WorklogSettingsModel
        let notePrompt: NotePromptModel
        let appChrome: AppChromeSettingsModel
        /// global-hotkeys AC-11: re-applies the shortcuts switch once the preferences are cleared,
        /// so they are on again without a relaunch. `nil` only where no shortcut controller is
        /// wired (a test rig); required, so the composition cannot drop it silently.
        let globalShortcuts: GlobalShortcutsSettingsModel?
    }

    /// `true` from confirmation until the outcome is known — the settings window disables the
    /// button meanwhile.
    private(set) var isResetting = false

    @ObservationIgnored private let controller: SessionController
    @ObservationIgnored private let coordinator: SessionPersistenceCoordinator
    @ObservationIgnored private let preferences: any AppChromePreferenceStoring
    @ObservationIgnored private let owners: FirstLaunchOwners

    init(controller: SessionController, coordinator: SessionPersistenceCoordinator,
         preferences: any AppChromePreferenceStoring, owners: FirstLaunchOwners) {
        self.controller = controller
        self.coordinator = coordinator
        self.preferences = preferences
        self.owners = owners
    }

    /// Checks whether a reset may be offered and, if so, reads the counts the confirmation names.
    /// Refused before any confirmation is shown (spec AC-11, AC-14).
    func request() async -> RequestOutcome {
        if let refusal = refusalNow() { return .refused(refusal) }
        do {
            return .confirm(try await coordinator.localDataCounts())
        } catch {
            return .refused(.countsUnreadable)
        }
    }

    /// Runs the reset in ADR-0003's order. Everything up to taking the latch and starting the hold
    /// happens on the main actor with no `await` in between, so the "no session in progress" check
    /// is judged at the moment of confirming and nothing can start after it (spec AC-12).
    func confirm() async -> ConfirmOutcome {
        if let refusal = refusalNow() { return .refused(refusal) }
        guard let latch = controller.takeStartLatch() else { return .refused(.resetInProgress) }
        coordinator.beginLocalDataReset()
        isResetting = true
        defer { isResetting = false }

        do {
            try await coordinator.removeAllLocalData()
        } catch {
            // The store is as it was, so what was held belongs in it. Preferences and open at
            // login were not touched — they change only once the data is gone (spec AC-13).
            await coordinator.endLocalDataReset(removed: false)
            controller.releaseStartLatch(latch)
            return .failed
        }

        preferences.clearFocusBarPreferences()
        await reseedFirstLaunchState()
        // From rest this also clears the position in the cycle (spec AC-11). Its snapshot write is
        // suppressed: the hold is still on, and the emptied store already reads as idle.
        controller.cancel()
        await coordinator.endLocalDataReset(removed: true)
        controller.releaseStartLatch(latch)

        // Last, and outside the store's outcome: a refusal here does not undo the reset (AC-16).
        let appChrome = owners.appChrome
        appChrome.refreshLoginItem()
        if appChrome.loginItemState != .off { appChrome.setOpenAtLogin(false) }
        return appChrome.loginItemState == .off ? .done : .doneButOpenAtLoginStillOn
    }

    /// ADR-0004's list, in the order a launch builds the same state.
    private func reseedFirstLaunchState() async {
        let settings = SessionPersistenceCoordinator.firstLaunchSettings
        coordinator.resetToFirstLaunch()
        controller.applyCommittedSettings(settings)
        owners.settingsController.resetToFirstLaunch(to: settings)
        owners.settingsForm.resyncFromController()
        owners.appChrome.resetToFirstLaunch()
        await owners.sound.resetToFirstLaunch()
        await owners.worklog.resetToFirstLaunch()
        await owners.notePrompt.resetToFirstLaunch()
        owners.globalShortcuts?.reloadFromPreferences()
    }

    private func refusalNow() -> Refusal? {
        if isResetting || controller.isStartLatched { return .resetInProgress }
        if Self.isSessionInProgress(controller.state) { return .sessionInProgress }
        if !coordinator.canReachStoredData { return .storedDataUnreachable }
        if !coordinator.hasFinishedLaunchRestore { return .restoreUnfinished }
        return nil
    }

    static func isSessionInProgress(_ state: TimerState) -> Bool {
        switch state {
        case .focus, .overtime, .breakRunning, .paused: return true
        case .idle, .awaitingNext: return false
        }
    }
}

// MARK: - What the Engineer is told

extension LocalDataReset {

    /// The confirmation's text (spec AC-09): each count, even when zero, every setting, and that it
    /// cannot be undone. The alert itself makes Cancel the default button (T12).
    static func confirmationMessage(for counts: LocalDataCounts) -> String {
        "This removes \(counted(counts.sessions, "recorded session")), "
            + "\(counted(counts.notes, "note")) and \(counted(counts.recentTaskNames, "recent task name")), "
            + "and returns every setting to its default. FocusBar returns to its first launch. "
            + "This cannot be undone."
    }

    static func message(for refusal: Refusal) -> String {
        switch refusal {
        case .sessionInProgress:
            return "Local data can't be reset while a session is in progress. Stop the session first."
        case .storedDataUnreachable:
            return "FocusBar can't reach its stored data in this launch, so it can't remove it. "
                + "Quitting and opening FocusBar again may let it."
        case .restoreUnfinished:
            return "FocusBar is still opening its stored data. Try again in a moment."
        case .countsUnreadable:
            return "FocusBar couldn't read its stored data, so it can't reset it now. Your data is unchanged."
        case .resetInProgress:
            return "A reset is already running."
        }
    }

    static let failedMessage =
        "The reset did not happen. Your sessions, notes and settings are unchanged."

    static let openAtLoginStillOnMessage =
        "Local data was reset, but FocusBar is still set to open at login. "
            + "Turn it off in System Settings › General › Login Items."

    private static func counted(_ n: Int, _ noun: String) -> String {
        "\(n) \(noun)\(n == 1 ? "" : "s")"
    }
}
