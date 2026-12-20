import Foundation
import FocusCore
import FocusData
@testable import FocusBar

// Test support for first-run-onboarding T4/T5: the welcome model over the REAL settings owners —
// `SettingsController` and `SettingsFormModel` committing through the real coordinator,
// `AppChromeSettingsModel`, `GlobalShortcutsSettingsModel` over a real `GlobalShortcutController` —
// with every macOS service a double, so "the same setting the settings window shows" (ADR-0003) is
// what the tests exercise, and every write can be counted (spec §6, "Start applied", "Skip applies
// nothing").

@MainActor
final class WelcomeRig {
    let clock = TestClock()
    let settingsStore: any SettingsStoring
    let session: SessionController
    let coordinator: SessionPersistenceCoordinator
    let preferences = InMemoryAppChromePreferences()
    let login: FakeLoginItem
    let presentation = RecordingPresentation()
    let appChrome: AppChromeSettingsModel
    let shortcutsRig: GlobalShortcutControllerTests.Rig
    let shortcuts: GlobalShortcutsSettingsModel
    let settingsController: SettingsController
    let form: SettingsFormModel
    /// The notifications port the welcome asks — `FakeWelcomeNotifications` unless a test passes a
    /// real `NotificationManager` over a fake centre.
    let notifications: any WelcomeNotificationAsking
    /// The endings the model reported, in order.
    private(set) var endings: [WelcomeEnding] = []

    /// `storedRhythm`: what the settings store holds at launch (`nil` — a fresh install, Deep Work).
    /// `settingsStore`: a spy by default, so writes can be counted and failed; a test that needs a
    /// real file passes a `SettingsStore` over an on-disk container.
    init(login state: LoginItemState = .off, storedRhythm: AppSettings? = nil,
         settingsStore: (any SettingsStoring)? = nil,
         notifications: (any WelcomeNotificationAsking)? = nil) async {
        self.notifications = notifications ?? FakeWelcomeNotifications()
        let spy = SpySettingsStoring()
        if let storedRhythm { await spy.setStubbedSettings(storedRhythm) }
        self.settingsStore = settingsStore ?? spy
        session = SessionController(clock: clock, tickInterval: .seconds(3600))
        coordinator = SessionPersistenceCoordinator(store: SpySessionStoring(), settingsStore: self.settingsStore)
        coordinator.attach(to: session)
        await coordinator.restore()
        let loaded = await coordinator.loadSettingsAtLaunch()
        session.applyCommittedSettings(loaded, isLaunchSeed: true)
        settingsController = SettingsController(loaded: loaded)
        settingsController.onCommit = AppComposition.settingsCommit(coordinator: coordinator, controller: session)
        form = SettingsFormModel(controller: settingsController)

        login = FakeLoginItem(reporting: state)
        appChrome = AppChromeSettingsModel(preferences: preferences, loginItem: login, presentation: presentation)
        shortcutsRig = await GlobalShortcutControllerTests.Rig()
        shortcuts = GlobalShortcutsSettingsModel(
            preferences: preferences, shortcuts: shortcutsRig.sut,
            labels: ShortcutLabels(provider: FixedKeyLabelProvider()))
        // What the launch does once the restore has finished (global-hotkeys AC-09).
        shortcuts.apply()
    }

    var owners: WelcomeOwners {
        WelcomeOwners(
            session: session, settingsForm: form,
            commitRhythm: AppComposition.settingsCommit(coordinator: coordinator, controller: session),
            appChrome: appChrome, shortcuts: shortcuts, notifications: notifications)
    }

    /// A welcome opened now, its endings recorded in `endings`.
    func openWelcome() -> WelcomeModel {
        let model = WelcomeModel(owners: owners)
        model.onEnd = { [weak self] in self?.endings.append($0) }
        return model
    }

    /// The settings the spy saved, in order (empty when a real store was passed).
    func savedSettings() async -> [AppSettings] {
        guard let spy = settingsStore as? SpySettingsStoring else { return [] }
        return await spy.savedSettings
    }

    /// Every write the welcome could make, as one value: settings saved, preference keys written,
    /// login items registered or unregistered, presentations applied, shortcut claims.
    struct Writes: Equatable {
        var settings: Int
        var preferences: [String]
        var loginChanges: Int
        var presentations: Int
        var shortcutClaims: Int
    }

    func writes() async -> Writes {
        Writes(settings: await savedSettings().count, preferences: preferences.writes,
               loginChanges: login.registerCalls + login.unregisterCalls,
               presentations: presentation.applied.count, shortcutClaims: shortcutsRig.registrar.claimCount)
    }
}

/// The welcome's notifications port with a scripted answer, counting requests.
@MainActor
final class FakeWelcomeNotifications: WelcomeNotificationAsking {
    var state: NotificationPermissionState = .notAsked
    /// What macOS answers the request with.
    var answer: NotificationPermissionState = .allowed
    private(set) var requests = 0
    private(set) var stateReads = 0

    func permissionState() async -> NotificationPermissionState {
        stateReads += 1
        return state
    }

    func requestPermissionFromWelcome() async -> NotificationPermissionState {
        requests += 1
        state = answer
        return state
    }
}

extension SpySettingsStoring {
    func setStubbedSettings(_ settings: AppSettings?) { stubbedSettings = settings }
}

extension RhythmPreset {
    /// The preset's four numbers over `base`'s behaviour toggles — what Start must commit.
    func applied(to base: AppSettings) -> AppSettings {
        AppSettings(
            focusDuration: focusDuration, shortBreakDuration: shortBreakDuration,
            longBreakDuration: longBreakDuration, focusesBeforeLongBreak: focusesBeforeLongBreak,
            overtimeEnabled: base.overtimeEnabled, autoStartEnabled: base.autoStartEnabled)
    }
}
