import AppKit
import SwiftUI
import SwiftData
import UserNotifications
import FocusCore
import FocusData

/// App-wide launch configuration. FocusBar is a **menu-bar agent by default** (spec §8):
/// `.accessory` activation policy + `LSUIElement` in `Info.plist` ⇒ a status-item presence with no
/// Dock icon and no default main window. Kept as a named constant so the scaffold smoke test can
/// assert the agent posture without launching the app.
///
/// Since app-chrome-settings this is the default presentation rather than the only one: the
/// Engineer can choose a Dock icon, and `AppDelegate.main()` then applies `.regular` instead
/// (`AppComposition.launchPresentation`). The bundle stays an agent either way, so a launch with
/// the default choice is exactly the launch FocusBar always had (ADR-0006).
/// `AppPresentation.agent.activationPolicy` must equal this — `ApplicationPresentationTests` checks.
enum AppConfiguration {
    static let activationPolicy: NSApplication.ActivationPolicy = .accessory
}

/// Pure app assembly (no business logic): builds ONE `SessionController` over the given clock and
/// wires it into both the `MenuBarController` title and the popover's `PopoverView`, so the status
/// item and the popover always reflect the same single state (spec §5 / §7 full-loop KPI).
enum AppComposition {
    /// `titleFormat` defaults to today's look for the tests that build a menu bar for other
    /// reasons; `applicationDidFinishLaunching` passes the stored choice, read before the store
    /// opens so the first frame is already in the Engineer's format (app-chrome-settings ADR-0001).
    @MainActor
    static func makeMenuBar(
        clock: any Clock, statusBar: NSStatusBar = .system, titleFormat: MenuBarTitleFormat = .default
    ) -> (SessionController, MenuBarController) {
        let controller = SessionController(clock: clock)
        let menuBar = MenuBarController(controller: controller, statusBar: statusBar, titleFormat: titleFormat)
        // The quit control is on the placeholder already, not only on the popovers
        // `wirePersistence` swaps in: a launch whose wiring is slow or never finishes is when a way
        // out matters most (fix record 2026-12-18-no-way-to-quit).
        menuBar.setPopoverContent(PopoverView(controller: controller, onQuit: menuBar.quitAction))
        return (controller, menuBar)
    }

    /// Wires the persistence coordinator (session-persistence) to observe `controller`. Split
    /// from `makeMenuBar` so tests can inject any `SessionStoring` — a real `SessionStore` or a
    /// double — without needing a real on-disk container.
    ///
    /// `storeIsDurable: false` means the app fell back to an in-memory container: writes will all
    /// *succeed* while nothing survives quit, so the coordinator is told up front to warn the
    /// Engineer rather than let a doomed session look protected (AC-10; review F02).
    ///
    /// NO parameter here is defaulted, and `enrichmentStore` is not optional (review round 7,
    /// R7-F2). All three used to default — `settingsStore`/`enrichmentStore` to `nil`,
    /// `storeIsDurable` to `true` — so dropping any one argument at `resolveLaunchStores`' production
    /// call compiled. For `enrichmentStore` that was mutation-proven silent: the coordinator's
    /// `performEnrichmentWrite` then takes its nil-store guard and reports every note, task-name,
    /// mute and history write `.saved` while writing nothing (spec §8's R2-F17 guard). A test with no
    /// enrichment store to hand passes `NoOpSessionEnrichmentStoring()` — spelled out, at the call
    /// site, where a reader can see it.
    ///
    /// Required HERE is a compile error at the `resolveLaunchStores` → `makePersistence` hop only
    /// (narrowed, review round 8, R8-F6: this said it made the guard "unreachable from the
    /// composition boundary"). The next hop, the `SessionPersistenceCoordinator(...)` call below,
    /// forwards into `init`'s still-defaulted `settingsStore:`/`enrichmentStore:` parameters, so
    /// dropping either argument there compiles. Tests pin it instead:
    /// `SessionFlowIntegrationTests.enrichmentStoreSharesOnePhysicalContainer` and
    /// `CompositionSettingsWiringTests.launchProductionStoreWiringThreadsDurabilityAndSettingsStoreIntoTheCoordinator`
    /// (each red when its argument is dropped — mutations B1, B2, executed round 8).
    ///
    /// `worklogStore` and `clock` (today-worklog T7) are required here for the same reason, and
    /// with the same limit: the coordinator's own `init` defaults both. A dropped `worklogStore`
    /// would not be silent on the read side — `readWorklogDay` answers `.failed` without one — but
    /// a dropped preference save would report success while writing nothing, and a dropped `clock`
    /// would stamp an unsaved completion from the system clock instead of the engine's.
    ///
    /// `localDataResetter` (app-chrome-settings T9) is required here for the same reason and with the
    /// same limit. Dropped, the coordinator's reset methods throw (`LocalDataResetUnavailable`), so
    /// every reset would fail — loud, but a feature silently gone. A composition test that never
    /// resets passes `UnavailableLocalDataResetter()`, spelled out at the call site.
    @MainActor
    static func makePersistence(
        controller: SessionController,
        store: any SessionStoring,
        settingsStore: (any SettingsStoring)?,
        enrichmentStore: any SessionEnrichmentStoring,
        worklogStore: any WorklogStoring,
        localDataResetter: any LocalDataResetting,
        clock: any Clock,
        storeIsDurable: Bool
    ) -> SessionPersistenceCoordinator {
        let coordinator = SessionPersistenceCoordinator(
            store: store, settingsStore: settingsStore, enrichmentStore: enrichmentStore,
            worklogStore: worklogStore, localDataResetter: localDataResetter, clock: clock
        )
        coordinator.attach(to: controller)
        if !storeIsDurable { coordinator.markStoreNotDurable() }
        return coordinator
    }

    /// T14: builds `NotificationManager` + `SoundPlayer` and registers BOTH as
    /// `SessionPersistenceCoordinator` secondary observers (ADR-0001/ADR-0003) — the caller must do
    /// this before any tick can possibly fire (`resolveLaunchStores`'s caller does, synchronously,
    /// before the launch restore task is even built).
    struct NotificationAndSound {
        let notifier: NotificationManager
        let sound: SoundPlayer
    }

    /// `soundPlayer` is required, not built here (review round 9, R9-F1), so a test can observe the
    /// player this function wires — `SessionFlowIntegrationTests.wireNotificationAndSoundWiresBothObserversTheControllerAndTheMuteStore`
    /// drives a live boundary through it. Before that test, the only caller in the test target
    /// asserted the delegate alone, and deleting either `addObserver` line, the `controller`
    /// assignment, or building the player over a NoOp store instead of `enrichmentStore` each
    /// passed the full bundle while shipping an app that never notified, never sounded, ignored
    /// every tapped action, or ignored mute. The production caller passes `NSSoundPlayer()`.
    /// `notifier.transitionFanOut` serves both sides of the notifier's staleness check — the tap
    /// (review round 11, R11-F5) and the delivery (review round 12, R12-F8) — and is pinned by
    /// `SessionFlowIntegrationTests.staleTapDuringAnInFlightWriteIsANoOp`,
    /// `completionDeliveredBehindAPendingTransitionIsInformational` and
    /// `tapOnACompletionFannedOutBehindLaterCommandsIsANoOp`, each of which fails without it.
    @MainActor
    static func wireNotificationAndSound(
        coordinator: SessionPersistenceCoordinator,
        controller: SessionController,
        enrichmentStore: any SessionEnrichmentStoring,
        notificationCenter: any UserNotificationCentering = UNUserNotificationCenter.current(),
        soundPlayer: any SystemSoundPlaying
    ) -> NotificationAndSound {
        let notifier = NotificationManager(center: notificationCenter)
        notifier.controller = controller
        // review session-flow F3: without this, `NotificationManager`'s `UNUserNotificationCenterDelegate`
        // conformance was never installed anywhere — a tapped notification action could never reach
        // the app in production, however correct `handleTappedAction` itself was.
        notificationCenter.setDelegate(notifier)
        // review round 11, R11-F5: without this, a tap landing while a later transition's write is
        // still in flight matches the old token and dispatches against the new state. Review round
        // 12, R12-F8: nor is a completion delivered in that window downgraded — it ships live
        // buttons, and its tap too dispatches against the new state. Both sides read this one
        // property, so without it neither sees the pending write (corrected, review round 14,
        // R14-T1: this said the tap would reject those buttons).
        notifier.transitionFanOut = coordinator
        let sound = SoundPlayer(player: soundPlayer, enrichmentStore: enrichmentStore)
        coordinator.addObserver(notifier.observe)
        coordinator.addObserver(sound.observe)
        return NotificationAndSound(notifier: notifier, sound: sound)
    }

    /// Everything the launch wiring produces, so the caller can retain it (and a test can assert it).
    struct PersistenceWiring {
        let coordinator: SessionPersistenceCoordinator
        let lifecycleObserver: AppLifecycleObserver
        /// The launch restore, exposed so a test can await it instead of sleeping.
        let restored: Task<Void, Never>
        /// T14: the settings side of the launch wiring — constructed only once the stored rhythm
        /// has loaded (see `wirePersistence` below), so it always starts from a real value, never
        /// a placeholder later replaced.
        let settingsController: SettingsController
        let settingsWindowController: SettingsWindowController
        /// The SAME `SettingsFormModel` instance `settingsWindowController`'s hosted content
        /// renders — exposed (review round 7, R7-4) so a test can drive a staged field edit/error
        /// through it and observe `resyncContent`'s effect across a close/reopen, the same way
        /// `openSettingsAction` below is exposed to drive the popover's Settings affordance.
        let settingsFormModel: SettingsFormModel
        /// The SAME closure instance passed as `PopoverView.onOpenSettings` in the popover swap
        /// below — exposed so a test can invoke exactly what the popover's "Settings…" button
        /// would (review round 4, F6: the wiring that connects the popover's affordance to
        /// `settingsWindowController.show()` was previously executed by no test at all).
        let openSettingsAction: () -> Void
        /// today-worklog T12/T13: the Today model, the side model the popover and both popover
        /// hooks share (`popoverSides.today` is `todayModel`), and the "Worklog" settings model the
        /// settings window renders — exposed so a test can drive exactly what the launch wired.
        let todayModel: TodayModel
        let popoverSides: PopoverSideModel
        let worklogSettingsModel: WorklogSettingsModel
        let appChromeModel: AppChromeSettingsModel
        let localDataReset: LocalDataReset
        let localDataResetPrompt: LocalDataResetPrompt
        /// global-hotkeys T12: the shortcut controller, the settings section's model, and the task
        /// that claims the combinations once the launch restore has finished (AC-09) — exposed so a
        /// test can await the claim instead of sleeping.
        let globalShortcuts: GlobalShortcutController
        let globalShortcutsModel: GlobalShortcutsSettingsModel
        let globalShortcutsClaimed: Task<Void, Never>
        /// first-run-onboarding T10: the welcome's one owner, and the launch's offer — which answers
        /// whether the welcome was shown — exposed so a test can await the decision instead of
        /// sleeping.
        let welcomePresenter: WelcomePresenter
        let welcomeOffered: Task<Bool, Never>
    }

    /// What the global shortcuts act on outside FocusBar (global-hotkeys ADR-0001): the system
    /// hot-key service, the input sources, the confirmation's on-screen surface and its clock.
    /// Required by `wirePersistence`, with no default: production passes the real ones from
    /// `applicationDidFinishLaunching` only; a test passes doubles, so no test claims the owner's
    /// real combinations or shows a panel over their screen.
    struct GlobalShortcutDependencies {
        let registrar: any GlobalShortcutRegistering
        let labelProvider: any KeyLabelProviding
        let presenter: any ConfirmationPresenting
        let scheduler: any DelayScheduling

        @MainActor
        static func system() -> Self {
            Self(registrar: SystemHotKeyRegistrar(), labelProvider: SystemKeyLabelProvider(),
                 presenter: ShortcutConfirmationPanel(), scheduler: TaskDelayScheduler())
        }
    }

    /// What the "App" settings section acts on outside FocusBar's own state: the preferences
    /// domain, macOS's login item and the app's Dock presentation (app-chrome-settings ADR-0001,
    /// ADR-0005, ADR-0006). Required by `wirePersistence`, with no default: production passes the
    /// real ones from `applicationDidFinishLaunching` only, and a test passes doubles, so no test
    /// registers the test host as a login item or switches its Dock presentation.
    struct AppChromeDependencies {
        let preferences: any AppChromePreferenceStoring
        let loginItem: any LoginItemControlling
        let presentation: any PresentationApplying
    }

    /// What the welcome acts on outside FocusBar's own state: its window, which orders itself front
    /// and activates the app, and the notification permission it can ask for (first-run-onboarding
    /// SAD §8, "Testing seams"). Required by `wirePersistence`, with no default: production passes
    /// `system(notifications:)` from `applicationDidFinishLaunching` only, with the launch's own
    /// `NotificationManager`; a test passes a recording window and a scripted permission, so no test
    /// puts a window in front of the owner's apps or asks macOS for permission.
    struct WelcomeDependencies {
        let makeWindow: @MainActor (WelcomeModel) -> any WelcomeWindowing
        let notifications: any WelcomeNotificationAsking

        @MainActor
        static func system(notifications: NotificationManager) -> Self {
            Self(makeWindow: { WelcomeWindowController(model: $0) }, notifications: notifications)
        }
    }

    /// The production Today model (today-worklog T12): the system pasteboard, the autoupdating
    /// calendar (so a time-zone or calendar change is seen at the next read without a relaunch),
    /// and a continuous-clock sleeper for the wait until the day boundary. Separate from
    /// `wirePersistence` so that function can take the model as a required argument and tests can
    /// pass one built on doubles — nothing reachable from a test constructs `SystemPasteboard`.
    @MainActor
    static func makeTodayModel(coordinator: SessionPersistenceCoordinator, clock: any Clock) -> TodayModel {
        TodayModel(
            coordinator: coordinator, clock: clock,
            calendar: { Calendar.autoupdatingCurrent },
            pasteboard: SystemPasteboard(),
            sleeper: { try await Task.sleep(for: $0) }
        )
    }

    /// The settings window's commit: the write through the coordinator, then the rhythm on the
    /// engine. A commit the local-data reset held and discarded answers `true` like a landed one;
    /// applying it would put the edits the reset replaced back on the engine, and the next session
    /// would run on them while the window shows the defaults (review 2026-12-19, finding 1; spec
    /// AC-15) — so the rhythm is applied only if no reset removed the data meanwhile
    /// (`SessionPersistenceCoordinator.localDataResetGeneration`). A commit already running when a
    /// reset begins is not held but waited for: the removal drains it first, so its row is removed
    /// with the rest and its rhythm is replaced by the re-seed (`drainSettingsCommits()`). A static function so the reset's
    /// own tests wire the same closure production does.
    @MainActor
    static func settingsCommit(
        coordinator: SessionPersistenceCoordinator, controller: SessionController
    ) -> (AppSettings) async -> Bool {
        { [weak coordinator, weak controller] settings in
            let generation = coordinator?.localDataResetGeneration
            let succeeded = await coordinator?.commitSettings(settings) ?? true
            guard coordinator?.localDataResetGeneration == generation else { return succeeded }
            controller?.applyCommittedSettings(settings)
            return succeeded
        }
    }

    /// The whole launch wiring: coordinator, wake observer, the notice-aware popover swap, the
    /// pre-open refresh hook, the launch restore, and (T14) the settings side — loading the stored
    /// rhythm, seeding `controller`'s one-shot-override baseline (T11), and building the settings
    /// controller + window.
    ///
    /// Extracted from `AppDelegate.applicationDidFinishLaunching` because nothing could reach it
    /// there. Once the delegate began skipping that block under the test harness, this wiring was
    /// executed by no test at all — deleting the wake observer, the popover swap, the hook or the
    /// restore left the entire gate green (review 2026-08-05 round 3, F34). The delegate now keeps
    /// only its guard and one call to this.
    ///
    /// `async` (T14): the settings load must complete before `SettingsController` exists, so there
    /// is no window where it could be opened showing a not-yet-loaded placeholder. This runs right
    /// after `makeMenuBar` — before the Engineer can plausibly interact with either the popover or
    /// the settings command — the same "loads before it can be acted on" guarantee the session
    /// restore below already gives, not a claim that the status item's own creation blocks on it.
    ///
    /// EVERY INPUT THE PRODUCTION PATH NEEDS IS REQUIRED HERE (review round 7, R7-F1). This function
    /// used to accept `coordinator:`, `restoreTask:` and `notePrompt:` as optionals defaulted to
    /// `nil`, building its own replacement for each one omitted. Round 6 (R6-F2) made the delegate →
    /// `completeLaunchWiring` hop structural, but `completeLaunchWiring` then forwarded into those
    /// three optionals, and deleting any one forwarding argument compiled with the whole gate green
    /// (mutation-proven, round 7): a missing `notePrompt:` rebuilt R5-F1's second model, a missing
    /// `restoreTask:` started a second `restore()` that could overlap the first, a missing
    /// `coordinator:` attached a second coordinator. There is now nothing to build and nothing to
    /// omit: the coordinator and `LaunchRestore` come in whole, and `store`/`settingsStore`/
    /// `storeIsDurable`/`notePromptBoundaryStore` — consumed only by the build-a-replacement branches
    /// — are gone. Tests that want the old "build it for me" convenience call
    /// `wirePersistenceForTesting` (test target only), which builds the missing pieces with the SAME
    /// production constructors (`makePersistence`, `makeLaunchRestoreTask`) and then calls this.
    @MainActor
    static func wirePersistence(
        controller: SessionController,
        menuBar: MenuBarController,
        coordinator: SessionPersistenceCoordinator,
        launchRestore: LaunchRestore,
        enrichmentStore: any SessionEnrichmentStoring,
        /// The Today side's model (today-worklog T12). Required and built by the caller — production
        /// passes `makeTodayModel(coordinator:clock:)` — rather than built here from defaulted
        /// parts: a default would hand every test that reaches a copy the system pasteboard, and
        /// the Engineer's real clipboard with it.
        todayModel: TodayModel,
        appChrome: AppChromeDependencies,
        globalShortcuts shortcutDependencies: GlobalShortcutDependencies,
        welcome welcomeDependencies: WelcomeDependencies,
        notificationCenter: NotificationCenter = NSWorkspace.shared.notificationCenter,
        notificationAuthorizationCenter: any UserNotificationCentering = UNUserNotificationCenter.current(),
        /// Threaded into `SettingsWindowController`'s own `commitTimeout` (review round 8, R8-1) —
        /// a test can inject a short bound to exercise the timeout path without a real 5s wait,
        /// mirroring `terminate`'s own injectable `restoreTimeout`/`flushTimeout`. Production keeps
        /// the same default `SettingsWindowController` already used.
        settingsCommitTimeout: Duration = AppComposition.terminateRestoreTimeout
    ) async -> PersistenceWiring {
        let observer = AppLifecycleObserver(coordinator: coordinator, notificationCenter: notificationCenter)

        // Round 5 (R5-F1): the SAME model `makeLaunchRestoreTask` established the boundary through.
        // A second model here — which this function built until round 5, and could still build
        // until round 7 whenever `notePrompt:` was omitted — shares nothing with the first but the
        // persisted flag, which is not written until after an `await`; `establishBoundaryIfNeeded()`'s
        // in-flight guard is per-INSTANCE, so both passed it (measured at two establishment writes by
        // `LaunchRestoreBoundaryOrderingTests.concurrentLaunchEstablishmentsEstablishTheBoundaryOnce`).
        let notePrompt = launchRestore.notePrompt
        // An idempotent safety net, NOT the ordering guarantee (corrected, review round 4, R4-F1).
        // When `makeLaunchRestoreTask` built `launchRestore` — production's only path — `notePrompt`
        // is the instance `launchRestore.task` drives, so whichever of the two calls runs first
        // performs the one establishment and the other finds it settled or in flight and awaits it:
        // no second write. Narrowed (review round 8, R8-F2): this used to say it always "finds the
        // boundary settled, or its establishment in flight" — not so when it runs first
        // (`concurrentLaunchEstablishmentsEstablishTheBoundaryOnce`'s order), nor for a
        // `LaunchRestore` assembled around a caller's own task (`wirePersistenceForTesting`'s
        // `restoreTask:` branch), where this call is the establishment.
        //
        // Round 3 (R3-F3) claimed THIS call site was the guarantee, "before `restore()`'s Task is
        // even created". It was not: `applicationDidFinishLaunching` creates that task first. See
        // `makeLaunchRestoreTask`'s doc.
        await notePrompt.establishBoundaryIfNeeded()
        let notificationSoundModel = NotificationSoundSettingsModel(
            enrichmentStore: enrichmentStore, notificationCenter: notificationAuthorizationCenter,
            coordinator: coordinator
        )

        // Swap in the notice-aware popover content now that the coordinator exists (makeMenuBar
        // built the plain, persistence-unaware content first — it has no coordinator to give it).
        // `persistenceAware`, not the memberwise initializer, at both swaps: see its doc (R8-F2).
        // Shared by both popover swaps, so the one the Engineer sees keys its reload on the same
        // count the hook below bumps (review round 19, R19-S1).
        let popoverOpens = PopoverOpenSignal()
        // One instance for both popover swaps and both hooks below, for the reason `popoverOpens`
        // is shared: the side the Engineer sees must be the side the hooks reset.
        let popoverSides = PopoverSideModel(today: todayModel)
        let worklogSettingsModel = WorklogSettingsModel(coordinator: coordinator)
        // global-hotkeys T12: built before the first popover swap so both swaps carry the hints.
        // Nothing is claimed here — see `globalShortcutsClaimed` below.
        let shortcutLabels = ShortcutLabels(provider: shortcutDependencies.labelProvider)
        let globalShortcuts = GlobalShortcutController(
            session: controller, persistence: coordinator, registrar: shortcutDependencies.registrar,
            sides: popoverSides,
            confirmation: ShortcutConfirmation(presenter: shortcutDependencies.presenter,
                                               scheduler: shortcutDependencies.scheduler),
            scheduler: shortcutDependencies.scheduler
        )
        let globalShortcutsModel = GlobalShortcutsSettingsModel(
            preferences: appChrome.preferences, shortcuts: globalShortcuts, labels: shortcutLabels
        )
        let shortcutHints = ShortcutHints(shortcuts: globalShortcuts, labels: shortcutLabels)
        menuBar.setPopoverContent(PopoverView.persistenceAware(
            controller: controller, persistence: coordinator, notePrompt: notePrompt,
            enrichmentStore: enrichmentStore, onOpenSettings: nil, onQuit: menuBar.quitAction,
            popoverOpens: popoverOpens,
            sides: popoverSides,
            shortcutHints: shortcutHints
        ))
        // today-worklog AC-17: a closed popover stops reading, and (below) every open starts on the
        // Timer side. Both go through the same call; the pre-open one is what the guarantee rests
        // on, since it does not depend on the close having been observed.
        menuBar.onDidClosePopover = { popoverSides.resetToTimer() }
        menuBar.onWillShowPopover = { [weak coordinator] in
            // AC-05: the picker re-reads the recent-task names on every open, so a name removed in
            // Settings since the last one is no longer suggested (review round 19, R19-S1). Bumped
            // synchronously, before the popover shows.
            popoverOpens.bump()
            // Synchronously too, so the popover is never shown on the Today side even for a frame.
            popoverSides.resetToTimer()
            guard let coordinator else { return }
            Task { @MainActor in
                // Before the notices are re-read, so a task name that saves now does not leave its
                // banner on screen (fix record 2026-12-19-task-name-never-retried).
                await coordinator.retryUnsavedTaskNames()
                await coordinator.refreshPendingNotice()
                // Flow G (AC-12): "the next time the Engineer opens the popover" — the same
                // pre-open refresh hook `pendingNotice` already uses.
                await notePrompt.refresh()
            }
        }

        // Restore before the Engineer can interact with the popover. MenuBarController's existing
        // Observation hook (menu-bar-mvp ADR-0003) re-syncs the title automatically once
        // `reconcile` changes `controller.state` inside `restore()` — no extra glue needed here.
        //
        // The caller built and published this task synchronously (review round 2, G5), mirroring
        // the coordinator's own F10 fix — this function's remaining work (loading settings,
        // building `SettingsController`) is `async`, so building the task HERE instead would leave
        // `launchRestoreTask` unset in the caller for the whole of that work, the same "terminate
        // sees nil" race F10 closed, just narrower.
        let restored = launchRestore.task

        // T14: load the stored rhythm (AC-02) and seed `controller`'s one-shot-override baseline
        // (T11) — a fresh install or a nil `settingsStore` both degrade to Deep Work, handled
        // inside `loadSettingsAtLaunch` itself, so this call is always safe.
        let loadedRhythm = await coordinator.loadSettingsAtLaunch()
        // `isLaunchSeed: true` (review round 2, G2/G3): this restores the previously-saved rhythm,
        // it is not an Engineer edit — without the flag, AC-06's "applies from next segment" note
        // could falsely claim a live edit was queued the instant the app opened, whenever the
        // stored rhythm had changed while it was closed (that IS AC-09's job to report, not AC-06's).
        controller.applyCommittedSettings(loadedRhythm, isLaunchSeed: true)
        let settingsController = SettingsController(loaded: loadedRhythm)
        settingsController.onCommit = settingsCommit(coordinator: coordinator, controller: controller)
        // review round 8, R8-1: a hung write's timeout never reached `onCommit` above, so nothing
        // told the coordinator the attempt failed — AC-10's notice stayed silent through the whole
        // visit.
        settingsController.onCommitTimeout = { [weak coordinator] in
            coordinator?.noteSettingsCommitTimedOut()
        }
        // Built once, outside the content closure (round 6, RD6-11): `makeContent()` below runs
        // only on the window's FIRST `show()` — reusing the SAME `SettingsFormModel` instance here
        // is what lets `resyncContent` reach back into it on every LATER `show()`, rather than the
        // model living only inside a closure the window controller can never revisit.
        let settingsFormModel = SettingsFormModel(controller: settingsController)

        // app-chrome-settings T12: the "App" section. A format change redraws the status item's
        // title at once (spec AC-07); the rest of its wiring needs the window controller, below.
        let appChromeModel = AppChromeSettingsModel(
            preferences: appChrome.preferences, loginItem: appChrome.loginItem, presentation: appChrome.presentation
        )
        appChromeModel.onFormatChange = { [weak menuBar] format in menuBar?.titleFormat = format }
        // The reset's alerts are sheets on the settings window, which is built after them: the
        // content closure below needs the section, and the section needs the alerts.
        weak var alertWindowSource: SettingsWindowController?
        let localDataReset = LocalDataReset(
            controller: controller, coordinator: coordinator, preferences: appChrome.preferences,
            owners: LocalDataReset.FirstLaunchOwners(
                settingsController: settingsController, settingsForm: settingsFormModel,
                sound: notificationSoundModel, worklog: worklogSettingsModel,
                notePrompt: notePrompt, appChrome: appChromeModel,
                globalShortcuts: globalShortcutsModel
            )
        )
        // first-run-onboarding AC-10: a reset that ran brings the welcome back once its message is
        // dismissed. The presenter needs the settings window, built below, so the prompt reaches it
        // the way the alerts reach that window.
        weak var welcomeSource: WelcomePresenter?
        let localDataResetPrompt = LocalDataResetPrompt(
            reset: localDataReset, alerts: SystemResetAlerts(window: { alertWindowSource?.window }),
            onResetDone: { welcomeSource?.showAfterReset() }
        )
        let appChromeSection = AppChromeSection(model: appChromeModel, resetPrompt: localDataResetPrompt)

        let settingsWindowController = SettingsWindowController(
            settingsController: settingsController, commitTimeout: settingsCommitTimeout
        ) {
            [weak controller, weak coordinator] in
            guard let controller else { return AnyView(EmptyView()) }
            return AnyView(SettingsView(
                model: settingsFormModel,
                sessionController: controller,
                storedRhythmAtLaunch: loadedRhythm,
                persistence: coordinator,
                notificationSoundModel: notificationSoundModel,
                worklogModel: worklogSettingsModel,
                appChrome: appChromeSection,
                globalShortcuts: globalShortcutsModel
            ))
        }
        alertWindowSource = settingsWindowController
        // Spec AC-05: the window stays open and in front across a change of Dock presentation. One
        // main-actor hop, so the activation-policy change has been applied before the window is
        // ordered front again.
        appChromeModel.onDockIconChange = { [weak settingsWindowController] in
            Task { @MainActor in settingsWindowController?.bringToFront() }
        }
        // review round 4, F15: without this, a notice that became pending while the window was
        // closed (or was pending before construction) would not be picked up until some later
        // popover open — mirrors `menuBar.onWillShowPopover` above.
        settingsWindowController.onWillShow = { [weak coordinator] in
            // Spec AC-04 (ADR-0005): open at login is read from macOS on every showing, before the
            // window is ordered front, so it never shows a state from before.
            appChromeModel.refreshLoginItem()
            Task { @MainActor in
                await coordinator?.refreshPendingNotice()
                await notificationSoundModel.refresh()
                await worklogSettingsModel.refresh()
            }
        }
        // round 6, RD6-11: a rejected value left in a field from a PRIOR visit (never validly
        // committed, so the stored rhythm itself was untouched) must not still be showing, with its
        // error, on the NEXT visit.
        settingsWindowController.resyncContent = { [weak settingsFormModel] in
            settingsFormModel?.resyncFromController()
        }

        // A second popover-content swap (review round 3, H16): `settingsWindowController` did not
        // exist yet at the first swap above, so the popover's "Settings…" affordance could not be
        // wired until now — AC-01b's Given is "no window currently visible", the exact state where
        // a ⌘, key equivalent on `NSApp.mainMenu` is unreachable (FocusBar is not the active app).
        let openSettingsAction: () -> Void = { [weak settingsWindowController] in settingsWindowController?.show() }
        // The status item's own menu offers settings too, from the same action instance.
        menuBar.openSettings = openSettingsAction
        menuBar.setPopoverContent(PopoverView.persistenceAware(
            controller: controller, persistence: coordinator, notePrompt: notePrompt,
            enrichmentStore: enrichmentStore, onOpenSettings: openSettingsAction,
            onQuit: menuBar.quitAction, popoverOpens: popoverOpens,
            sides: popoverSides,
            shortcutHints: shortcutHints
        ))

        // AC-09: the combinations are claimed only once any running session has been restored, so
        // a press can never race the restore. A launch whose store could not be opened still
        // finishes its restore and claims them (AC-12).
        let globalShortcutsClaimed = Task { @MainActor in
            await restored.value
            globalShortcutsModel.apply()
        }

        // first-run-onboarding T10 (ADR-0004): the welcome's one owner. Each showing builds its model
        // over the owners as they are then, so a welcome after a reset snapshots the defaults.
        // The settings window's own commit path: the write through the coordinator, then the rhythm
        // on the engine unless a reset intervened (`settingsCommit`'s doc).
        let welcomeRhythmCommit = settingsCommit(coordinator: coordinator, controller: controller)
        let welcomePresenter = WelcomePresenter(dependencies: WelcomePresenter.Dependencies(
            preferences: appChrome.preferences,
            storeIsDurable: { [weak coordinator] in coordinator?.canReachStoredData ?? false },
            holdsAnyRecord: { [weak coordinator] in
                guard let coordinator else { throw StoredDataNotReachable() }
                return try await coordinator.holdsAnyRecord()
            },
            session: controller,
            makeModel: {
                WelcomeModel(owners: WelcomeOwners(
                    session: controller, settingsForm: settingsFormModel, commitRhythm: welcomeRhythmCommit,
                    appChrome: appChromeModel, shortcuts: globalShortcutsModel,
                    notifications: welcomeDependencies.notifications))
            },
            makeWindow: welcomeDependencies.makeWindow,
            showSettings: { [weak settingsWindowController] in settingsWindowController?.show() },
            presentLoginMessage: { appChromeModel.presentLoginItemMessage($0) }
        ))
        welcomeSource = welcomePresenter
        // Spec AC-06: decided once the restore has returned — after the claim, which awaits it too,
        // so the welcome's shortcut rows show whether each combination was claimed.
        let welcomeOffered = Task { @MainActor in
            await globalShortcutsClaimed.value
            return await welcomePresenter.offerAtLaunch()
        }

        return PersistenceWiring(
            coordinator: coordinator, lifecycleObserver: observer, restored: restored,
            settingsController: settingsController, settingsWindowController: settingsWindowController,
            settingsFormModel: settingsFormModel, openSettingsAction: openSettingsAction,
            todayModel: todayModel, popoverSides: popoverSides, worklogSettingsModel: worklogSettingsModel,
            appChromeModel: appChromeModel, localDataReset: localDataReset,
            localDataResetPrompt: localDataResetPrompt,
            globalShortcuts: globalShortcuts, globalShortcutsModel: globalShortcutsModel,
            globalShortcutsClaimed: globalShortcutsClaimed,
            welcomePresenter: welcomePresenter, welcomeOffered: welcomeOffered
        )
    }

    /// Everything `applicationDidFinishLaunching`'s Task tail retains, bundled as ONE value (review
    /// round 17, test-adequacy): that Task previously assigned `lifecycleObserver`,
    /// `settingsController`, `settingsWindowController`, and `settingsMenuTarget` as four SEPARATE
    /// statements — mutation-proven, dropping the last two (keeping the first two) left the whole
    /// gate green, since nothing exercises that closure at all (measured: 0% coverage). The
    /// consequences are silent, not a crash: without a retained `settingsWindowController`,
    /// `applicationShouldTerminate` → `handleShouldTerminate` derives `awaitingSettingsCommit` from
    /// `nil` (see `handleShouldTerminate`), reintroducing F12 — a ⌘Q during an in-flight settings commit no longer
    /// waits for it; without a retained `settingsMenuTarget`, the ⌘, Settings command silently stops
    /// working, since an `NSMenuItem`'s `target` is not itself a strong reference
    /// (`installAppMenu`'s own doc). Bundling into one struct, assigned to ONE stored property,
    /// closes the "assign three of four" bug class structurally: there is no longer a fourth
    /// statement to forget.
    /// The presentation `AppDelegate.main()` applies before the run loop (app-chrome-settings
    /// AC-06b): the stored Dock choice — except in the unit-test host, which always launches as the
    /// agent. The host is this app, so it would otherwise read the developer's own FocusBar
    /// preference and give the whole suite a Dock icon, the way an unguarded store once wrote the
    /// developer's real data (see `AppDelegate.isRunningUnitTests`).
    static func launchPresentation(storedShowsDockIcon: Bool, isRunningUnitTests: Bool) -> AppPresentation {
        isRunningUnitTests ? .agent : AppPresentation(showsDockIcon: storedShowsDockIcon)
    }

    /// What FocusBar does when macOS reopens it or it becomes active (app-chrome-settings AC-06,
    /// AC-17): `ActivationResponse` decides from the event and the app's real facts, and the
    /// settings window is shown when it says so. Returns whether it was.
    ///
    /// - `presentation`: what the app is actually in (`AppPresentation(activationPolicy:)`), not
    ///   the stored choice.
    /// - `menuBar`: its own-click mark is consumed for a became-active event only, so a reopen never
    ///   spends the mark a following activation needs.
    /// - `showSettings`: `nil` until the launch wiring has built the settings window — the rule's
    ///   "launch finished" fact (SAD §11: a reopen in the first instants of a launch shows nothing).
    /// How long a became-active event waits before `handleActivation` decides it. A click on one of
    /// FocusBar's notifications activates the app (with the Dock icon shown) and delivers its
    /// response through `NotificationManager.onResponse`; nothing orders the two, so the decision
    /// waits long enough for a response that follows the activation to mark it. Well inside the
    /// own-activation window (`MenuBarController.ownClickActivationWindow`), so a mark made just
    /// before the activation is still read. Unmeasured on a real notification click — the test host
    /// cannot post one (T12 outcome).
    static let activationSettleDelay: Duration = .milliseconds(250)

    /// How long after `applicationDidFinishLaunching` returns a became-active event counts as the
    /// launch's own activation (`ActivationFacts.isLaunchActivation`, spec AC-06b). Measured from
    /// the return, not the call: the store opens synchronously inside it, and the launch's
    /// activation is delivered only after it (`AppDelegate.launchedAt`). Opening FocusBar from
    /// Finder activates it as it starts; an Engineer switching to it with the app switcher within
    /// this long of the launch finishing is the case given up. The author's choice under the owner's standing
    /// instruction, not an owner decision; unmeasured against a real Finder launch — the test host
    /// cannot launch the app (review 2026-12-19, finding 3).
    static let launchActivationWindow: Duration = .seconds(2)

    /// Whether a became-active event at `now` is the launch's own activation: before launch has
    /// been recorded at all, or within `launchActivationWindow` of it. Sampled when the event
    /// arrives, not after `activationSettleDelay`.
    static func isLaunchActivation(now: ContinuousClock.Instant, launchedAt: ContinuousClock.Instant?) -> Bool {
        guard let launchedAt else { return true }
        return now - launchedAt < launchActivationWindow
    }

    /// Returning to FocusBar re-reads open at login only while the settings window is on screen
    /// (spec AC-04: "returns to FocusBar from another app while the window is open"), and not when
    /// the activation is FocusBar's own click on the menu-bar item or a notification. Unconditional,
    /// it queried the login service on every activation — and with the Dock icon shown a click on
    /// the menu-bar item activates the app, so opening the popover gained a query spec §6 budgets
    /// at zero (review 2026-12-19, finding 4). The window check alone left that query whenever the
    /// window was open behind another app (round 2, R2-4): the click mark is read here without
    /// being spent, since `handleActivation` consumes it afterwards. Such a click does not bring
    /// the window forward, and a window brought forward later re-reads in `onWillShow`.
    @MainActor
    static func refreshLoginItemOnBecomingActive(
        _ model: AppChromeSettingsModel?, settingsWindowController: SettingsWindowController?,
        menuBar: MenuBarController?
    ) {
        guard settingsWindowController?.window?.isVisible == true,
              menuBar?.hasRecentOwnClickMark != true else { return }
        model?.refreshLoginItem()
    }

    /// Marks every notification response as an activation FocusBar caused itself, the way a click
    /// on the status item is marked (`MenuBarController.markOwnActivation()`), so that with the Dock
    /// icon shown it never opens the settings window (app-chrome-settings T12, the T5 note).
    @MainActor
    static func markNotificationResponsesAsOwnActivations(notifier: NotificationManager, menuBar: MenuBarController) {
        notifier.onResponse = { [weak menuBar] in menuBar?.markOwnActivation() }
    }

    /// What `handleActivation`'s `bringWelcomeForward` is for this presenter: the presenter's
    /// `bringToFront` while its welcome is open, `nil` otherwise — including before the launch wiring
    /// has built it (first-run-onboarding ADR-0004).
    @MainActor
    static func welcomeForward(_ presenter: WelcomePresenter?) -> (@MainActor () -> Void)? {
        guard let presenter, presenter.isOpen else { return nil }
        return { presenter.bringToFront() }
    }

    /// - `bringWelcomeForward`: non-`nil` exactly while the welcome is open — the rule's
    ///   `welcomeIsOpen` fact, as `showSettings`'s presence is its `launchFinished` (first-run-
    ///   onboarding ADR-0004). Required, with no default, so a caller cannot forget the welcome.
    @MainActor
    @discardableResult
    static func handleActivation(
        _ event: ActivationEvent, presentation: AppPresentation, menuBar: MenuBarController?,
        hasVisibleWindow: Bool, isLaunchActivation: Bool, showSettings: (@MainActor () -> Void)?,
        bringWelcomeForward: (@MainActor () -> Void)?
    ) -> Bool {
        let fromMenuBarClick = event == .becameActive && (menuBar?.consumeOwnClickMark() ?? false)
        let facts = ActivationFacts(
            presentation: presentation,
            hasVisibleWindow: hasVisibleWindow,
            launchFinished: showSettings != nil,
            activationFromMenuBarClick: fromMenuBarClick,
            isLaunchActivation: isLaunchActivation,
            welcomeIsOpen: bringWelcomeForward != nil
        )
        switch ActivationResponse.target(for: event, facts) {
        case .none:
            return false
        case .settings:
            guard let showSettings else { return false }
            showSettings()
            return true
        case .welcome:
            guard let bringWelcomeForward else { return false }
            bringWelcomeForward()
            return true
        }
    }

    struct LaunchTail {
        let lifecycleObserver: AppLifecycleObserver
        let settingsController: SettingsController
        let settingsWindowController: SettingsWindowController
        let settingsMenuTarget: SettingsMenuTarget
        let appChromeModel: AppChromeSettingsModel
        /// Released by the quit path (global-hotkeys AC-09).
        let globalShortcuts: GlobalShortcutController
        /// Where activations go while the welcome is open (first-run-onboarding AC-08).
        let welcomePresenter: WelcomePresenter
        /// The launch's offer of the welcome, answering whether it showed — carried so a test
        /// through this exact function can await the decision instead of sleeping.
        let welcomeOffered: Task<Bool, Never>
    }

    /// `wirePersistence` above, plus `installAppMenu`, as the ONE call
    /// `applicationDidFinishLaunching`'s Task tail makes — see `LaunchTail`'s own doc for why.
    /// Directly testable: a test can call this exact function (not a duplicate) and assert the
    /// returned `settingsMenuTarget`'s ⌘, action shows the SAME `settingsWindowController` instance
    /// the tail carries, closing the coverage gap `installAppMenu` alone (called and asserted only
    /// with a hand-built `SettingsWindowController` in its own tests) could not: that it is THIS
    /// launch's window controller, retained long enough to matter, not a detached one.
    ///
    /// Every parameter is required and forwarded whole (review round 7, R7-F1/R7-F2). Round 6 made
    /// `launchRestore` whole here but forwarded its halves into `wirePersistence`'s defaulted
    /// optionals, and `enrichmentStore` stayed `= nil` — so deleting a forwarding argument, or the
    /// production call's `enrichmentStore:`, compiled with the gate green. The latter handed the
    /// popover and the settings window `NoOpSessionEnrichmentStoring`: no autocomplete, an empty
    /// recent-task list, and a mute toggle that read back as unmuted on every reopen. (Corrected,
    /// review round 8, R8-F6: this said the toggle "never saved". It did save —
    /// `NotificationSoundSettingsModel.setSoundMuted` wrote through `coordinator.saveSoundMuted`,
    /// whose coordinator held the real store — but `refresh()` read the mute state back from the
    /// no-op.) `wirePersistence` now takes `coordinator`, `launchRestore` and `enrichmentStore`
    /// non-optionally, so each omission at either hop is a compile error. The view initialisers it
    /// calls have no defaults for what it passes them either (review round 8, R8-F1/R8-F2), so an
    /// omission there is a compile error too — required, not always non-optional:
    /// `PopoverView.persistenceAware`'s inputs are non-optional except `onOpenSettings`, which is
    /// optional with no default (`wirePersistence`'s first swap passes `nil`), and
    /// `SettingsView.init(model:...)` takes `persistence` and `notificationSoundModel` as optionals
    /// with no default (corrected, review round 9, R9-F8: this said both views took them
    /// "non-optionally"; and round 10, R10-F6: round 9's correction called every
    /// `persistenceAware` input non-optional).
    /// `notePromptBoundaryStore` is no longer a parameter here at all: `wirePersistence` never builds
    /// a model now, so the only consumer of a boundary store is `makeLaunchRestoreTask`, where it
    /// stays required (R6-F3; the R4-F10 leak it prevents is recorded there).
    @MainActor
    static func completeLaunchWiring(
        controller: SessionController, menuBar: MenuBarController,
        coordinator: SessionPersistenceCoordinator,
        /// The launch restore task AND the note-prompt model it established the boundary through,
        /// taken together (review round 5, R5-F1; round 6, R6-F2).
        launchRestore: LaunchRestore,
        enrichmentStore: any SessionEnrichmentStoring,
        todayModel: TodayModel,
        appChrome: AppChromeDependencies,
        globalShortcuts: GlobalShortcutDependencies,
        welcome: WelcomeDependencies
    ) async -> LaunchTail {
        let wiring = await wirePersistence(
            controller: controller, menuBar: menuBar, coordinator: coordinator,
            launchRestore: launchRestore, enrichmentStore: enrichmentStore, todayModel: todayModel,
            appChrome: appChrome, globalShortcuts: globalShortcuts, welcome: welcome
        )
        let target = installAppMenu(windowController: wiring.settingsWindowController)
        return LaunchTail(
            lifecycleObserver: wiring.lifecycleObserver, settingsController: wiring.settingsController,
            settingsWindowController: wiring.settingsWindowController, settingsMenuTarget: target,
            appChromeModel: wiring.appChromeModel, globalShortcuts: wiring.globalShortcuts,
            welcomePresenter: wiring.welcomePresenter, welcomeOffered: wiring.welcomeOffered
        )
    }

    /// The launch restore task PLUS the note-prompt model whose boundary it established.
    ///
    /// They travel together (round 5, R5-F1). What makes the popover's model the one the boundary
    /// was established through is not this type alone — round 6 claimed that, while
    /// `wirePersistence` one hop below still accepted a defaulted `notePrompt:` it would replace when
    /// omitted (R7-F1). It is that `completeLaunchWiring` and `wirePersistence` both take this value
    /// as a required parameter, and `wirePersistence` has no `NotePromptModel(` construction left:
    /// `makeLaunchRestoreTask` is the only production site that builds one. Round 4 returned the task
    /// alone and let each side build its own model — see
    /// `NotePromptModel.establishBoundaryIfNeeded()`'s doc for what that cost.
    @MainActor
    struct LaunchRestore {
        let task: Task<Void, Never>
        let notePrompt: NotePromptModel
    }

    /// Builds the launch restore task with the note-prompt upgrade boundary established FIRST, in
    /// the same Task — the happens-before edge AC-08 depends on (review round 4, R4-F1).
    ///
    /// This function exists to be the ONE place that ordering lives, and to be directly callable by
    /// a test. Round 3 (R3-F3) expressed the same intent as a call order across two sibling Tasks in
    /// `applicationDidFinishLaunching` — `restoreTask` created first, the boundary reached later via
    /// `completeLaunchWiring` — and documented it as a guarantee. It was not one: the boundary won
    /// only because `restore()` suspends on `loadLiveSnapshot()` before writing. Worse,
    /// `applicationDidFinishLaunching` is skipped wholesale under `isRunningUnitTests`, so no test
    /// could observe the ordering either way, and deleting the boundary call left the entire gate
    /// green.
    ///
    /// Sequencing the two inside one Task makes the edge structural: `restore()` cannot begin until
    /// `establishBoundaryIfNeeded()` has returned, whatever the scheduler does.
    ///
    /// THIS FUNCTION IS THE SOLE CONSTRUCTOR of production's note-prompt model (review round 6,
    /// R6-F2, correcting round 5's doc): it always builds `boundaryModel` itself and returns it as
    /// `LaunchRestore.notePrompt` — there is no parameter here to pass an existing model into, and
    /// no `nil` to opt out of building one. `completeLaunchWiring` and `wirePersistence` take that
    /// returned instance as a required parameter and contain no `NotePromptModel(` construction of
    /// their own (review round 7, R7-F1 — round 6 wrote this paragraph while `wirePersistence` still
    /// built a replacement whenever its defaulted `notePrompt:` was omitted). Round 4 built a SECOND
    /// model in `wirePersistence` instead, reasoning that both read the same injected
    /// `boundaryStore` and the operation is idempotent. That was wrong (round 5, R5-F1): the "once,
    /// ever" guard is the model's own per-instance in-flight `Task`, so two models shared only the
    /// persisted flag — which is not written until after an `await` — and both passed the guard.
    /// Measured at two establishment writes by
    /// `LaunchRestoreBoundaryOrderingTests.concurrentLaunchEstablishmentsEstablishTheBoundaryOnce`.
    ///
    /// `coordinator` is reused directly for the note-prompt model's own coordinator (review round 6,
    /// R6-F4). A second, optional `coordinatorForNotePrompt` parameter used to sit alongside it, and
    /// every test call site omitted it — so production's shape (a note-prompt model that actually
    /// routes writes through the coordinator, counting failures for AC-10) ran in no test at all,
    /// the same "the double ran real code while the shipping adapter ran none" split that hid R4-F3
    /// for four rounds, one level up. No call site legitimately wants two different coordinators.
    ///
    /// `notePromptBoundaryStore` is NOT defaulted (review round 6, R6-F3 — same fix as R5-F14 one
    /// parameter over, in `completeLaunchWiring`). It used to default to `UserDefaults.standard`, so
    /// a test that omitted it wrote a synthetic session's boundary keys into the SHIPPED app's own
    /// preference domain — measured, not theorised: `defaults delete com.focusbar.app`, run the test
    /// alone, the keys came back. Production has exactly one call site, so requiring it costs
    /// nothing and makes the leak a compile error.
    ///
    /// RESIDUAL, stated because it is the one hop no test reaches (round 5, R5-F13): a test driving
    /// THIS function drives the ordering, but not the delegate's choice to call it.
    /// `applicationDidFinishLaunching` also calls `makeMenuBar`, `resolveLaunchStores`,
    /// `wireNotificationAndSound` and `completeLaunchWiring`, and is skipped wholesale under
    /// `isRunningUnitTests` — so replacing the call below with a bare `Task { await
    /// coordinator.restore() }` leaves the entire gate green. Same class as `resolveLaunchStores`'
    /// own recorded residuals; recorded in `sad.md` §11.
    ///
    /// `enrichmentStore` is required (review round 7, R7-F2). It used to default to `nil`, falling
    /// back to `NoOpSessionEnrichmentStoring` — whose `noteResolutionStatus` answers "resolved" for
    /// every session — so dropping it from the production call compiled and left the note prompt
    /// never offering anything, with the gate green (mutation-proven, round 7).
    @MainActor
    static func makeLaunchRestoreTask(
        coordinator: SessionPersistenceCoordinator,
        sessionStore: any SessionStoring,
        enrichmentStore: any SessionEnrichmentStoring,
        notePromptBoundaryStore: any NotePromptBoundaryStoring
    ) -> LaunchRestore {
        let boundaryModel = NotePromptModel(
            sessionStore: sessionStore,
            enrichmentStore: enrichmentStore,
            coordinator: coordinator,
            boundaryStore: notePromptBoundaryStore
        )
        let task = Task { @MainActor in
            await boundaryModel.establishBoundaryIfNeeded()
            await coordinator.restore()
        }
        return LaunchRestore(task: task, notePrompt: boundaryModel)
    }

    /// How long `terminate` waits for the launch restore before proceeding to flush anyway.
    ///
    /// SwiftData's underlying read is a blocking I/O call Swift's cooperative cancellation cannot
    /// interrupt, so a locked or stalled volume can leave `restore()` suspended indefinitely.
    /// Before this bound, `terminate` awaited it unconditionally — a stuck read made the app
    /// unquittable, and macOS would report "cancelled logout" at shutdown (review round 5, F56).
    /// Chosen well above the §6 restore budget (≤500 ms @ 1000 records) so a healthy, merely slow
    /// launch is never affected.
    static let terminateRestoreTimeout: Duration = .seconds(5)

    /// How long `terminate` waits for `flushBeforeExit()` — including its drain of both the
    /// `pendingWrite` and `pendingWake` chains, and its own final write, looped until neither
    /// chain moves during that write (round 9, F100) — before replying anyway.
    ///
    /// `restoreTimeout` alone only bounded the launch READ; `flushBeforeExit()`, called
    /// immediately after, makes the identical class of blocking SwiftData call with no bound at
    /// all — and a stuck volume is a more common failure moment AT QUIT than at launch. Without
    /// this, the app was still unquittable on exactly the failure F56 was raised to prevent, one
    /// line later (review round 6, F68). Same 10×-over-budget reasoning as `terminateRestoreTimeout`.
    ///
    /// **The bounds are sequential, not shared** (round 7, F78): `terminate` awaits the launch
    /// restore, then a local-data reset in progress, then the settings window's close-commit —
    /// each bounded by `restoreTimeout` — and only then the flush, bounded by `flushTimeout`. Every
    /// step stuck delays `reply(true)` by up to their SUM — 20 s at the current values. That
    /// composite figure, not either constant in isolation, is what actually bounds how long a
    /// "cancelled logout" (F56) can be observed to hang for. (Said "10 s" for the two-step version;
    /// the close-commit wait (F12) and the reset wait (review 2026-12-19, finding 2) each added a
    /// step — corrected in round 2, R2-5.)
    static let terminateFlushTimeout: Duration = .seconds(5)

    /// Races `task` against `timeout`, returning as soon as either finishes — WITHOUT waiting for
    /// the loser to actually complete. That distinction is the whole point: `withTaskGroup` joins
    /// every child task before returning, so cancelling the slow side there still blocks until it
    /// finishes, which a non-cooperating stuck read never does. Two unstructured `Task`s racing to
    /// resume one continuation once each returns the instant the winner resumes; the loser is
    /// abandoned, not awaited.
    @MainActor
    private static func awaitWithTimeout(_ task: Task<Void, Never>?, timeout: Duration) async {
        guard let task else { return }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let latch = ResumeOnce(continuation)
            Task { @MainActor in
                await task.value
                latch.resume()
            }
            Task { @MainActor in
                try? await Task.sleep(for: timeout)
                latch.resume()
            }
        }
    }

    /// Durability at exit (sad.md §5/§8, spec §6): block termination until the final snapshot is
    /// durable, and never let a ⌘Q race ahead of an in-flight launch restore.
    ///
    /// Extracted from `AppDelegate.applicationShouldTerminate` because nothing could reach it
    /// there — no test constructs `AppDelegate`, so replacing `.terminateLater` with
    /// `.terminateNow`, or deleting the reply call, left the whole gate green while silently
    /// dropping the final snapshot or hanging every quit forever (review 2026-08-05 round 4, F47).
    ///
    /// `restored` is `wirePersistence`'s launch-restore handle, awaited FIRST (bounded by
    /// `restoreTimeout`, F56): `flushBeforeExit()` drains both write chains, but NEITHER is
    /// populated for the whole of `restore()`'s disk read — so a ⌘Q landing during that read found
    /// nothing to wait for and flushed the engine's still-idle state over whatever `restore()` was
    /// about to apply. (Said "only drains `pendingWrite`" until round 10's F111; that has been
    /// untrue since round 8 taught the drain to await `pendingWake` too — round 9's F104 corrected
    /// the same claim one function above this one and missed this copy. The F45 argument the
    /// sentence supports is unaffected; only its premise was stale.)
    /// (F45's guard 1 — genuinely load-bearing, confirmed by mutation in
    /// `CompositionPersistenceTests`, not merely defence-in-depth as an earlier round claimed,
    /// round 5 F55; the coordinator's own `hasCompletedRestore` check is guard 2). The flush itself
    /// is then bounded by `flushTimeout` (F68) — wrapped as its own `Task` so `awaitWithTimeout` can
    /// race it exactly as it races `restored`.
    ///
    /// Between the two, a local-data reset in progress is awaited to its end
    /// (`SessionPersistenceCoordinator.awaitLocalDataResetEnd()`, review 2026-12-19, finding 2),
    /// bounded by `restoreTimeout` too.
    @MainActor
    static func terminate(
        coordinator: SessionPersistenceCoordinator?,
        awaiting restored: Task<Void, Never>?,
        awaitingSettingsCommit settingsCommit: Task<Void, Never>? = nil,
        restoreTimeout: Duration = terminateRestoreTimeout,
        flushTimeout: Duration = terminateFlushTimeout,
        releasing shortcuts: GlobalShortcutController? = nil,
        reply: @escaping @MainActor (Bool) -> Void
    ) -> NSApplication.TerminateReply {
        // global-hotkeys AC-09: first and synchronously, before any wait below, so neither
        // combination is held for the rest of the quit — whichever other app uses them gets them.
        // `releaseAll()` also refuses every later claim, so the launch claim still waiting on the
        // restore awaited below, or a reset finishing during the quit, cannot take them back
        // (review F1, pinned by `GlobalShortcutCompositionTests.quitBeforeTheClaimStaysReleased`).
        shortcuts?.releaseAll()
        guard let coordinator else { return .terminateNow }
        Task { @MainActor in
            await awaitWithTimeout(restored, timeout: restoreTimeout)
            // A local-data reset in progress finishes first (review 2026-12-19, finding 2): cut off
            // mid-way, the flush below could write the removed session back into the emptied store.
            // Bounded by the restore timeout for the same reason as the line above; if it trips,
            // `flushBeforeExit()` writes nothing while the reset still holds.
            let resetEnd = Task { @MainActor in await coordinator.awaitLocalDataResetEnd() }
            await awaitWithTimeout(resetEnd, timeout: restoreTimeout)
            // The settings window's close-commit (F12) races the same way the launch restore does
            // (F45/F56 above) — bounded by the same restore timeout rather than a third constant,
            // since it is the same class of "a stuck volume must not hang quit forever" bound.
            await awaitWithTimeout(settingsCommit, timeout: restoreTimeout)
            let flush = Task { @MainActor in await coordinator.flushBeforeExit() }
            await awaitWithTimeout(flush, timeout: flushTimeout)
            reply(true)
        }
        return .terminateLater
    }

    /// `applicationShouldTerminate`'s full body (review round 8, R8-4b): extracted because nothing
    /// could reach the delegate method directly — no test constructs `AppDelegate` (see its own
    /// comment on `isRunningUnitTests`) — so a broken derivation of `awaitingSettingsCommit` (the
    /// exact wiring F12 depends on: `settingsWindowController?.pendingCloseCommit`) was asserted by
    /// no test; `terminateAwaitsSettingsCloseCommitBeforeReplying` passed the handle to `terminate`
    /// by hand instead of letting production derive it from the window controller. Mirrors
    /// `wirePersistence`'s own extraction (F34) for the same reason.
    @MainActor
    static func handleShouldTerminate(
        coordinator: SessionPersistenceCoordinator?,
        launchRestoreTask: Task<Void, Never>?,
        settingsWindowController: SettingsWindowController?,
        globalShortcuts: GlobalShortcutController?,
        reply: @escaping @MainActor (Bool) -> Void
    ) -> NSApplication.TerminateReply {
        terminate(
            coordinator: coordinator,
            awaiting: launchRestoreTask,
            awaitingSettingsCommit: settingsWindowController?.pendingCloseCommit,
            releasing: globalShortcuts,
            reply: reply
        )
    }

    /// A `ModelContainer` plus whether it is the real on-disk one.
    struct ResolvedStore {
        let container: ModelContainer
        /// `false` when the on-disk container could not be opened, or did not open within
        /// `storeOpenTimeout`, and this is the in-memory fallback — nothing written to it survives
        /// the process.
        let isDurable: Bool
    }

    /// How long launch waits for the on-disk store to open before it carries on with the
    /// in-memory fallback and AC-11's notice (fix record 2026-12-19-store-open-unbounded).
    ///
    /// Not spec §6's 2000 ms upgrade budget. That budget is a performance target, checked by
    /// `RestoreLatencyTests`; this is the point past which an open is treated as hung. An open cut
    /// off here would have finished later and been durable, and the Engineer loses this launch's
    /// sessions to the in-memory store instead — worth it for a hang, too high a price for an open
    /// that is merely slow on a busy disk at login. Ten seconds is the author's choice under the
    /// owner's standing instruction, not an owner decision.
    static let storeOpenTimeout: Duration = .seconds(10)

    /// Runs `work` on a thread of its own and waits at most `timeout` for it: its result if it
    /// finished in time, otherwise `nil`. Blocks the calling thread while it waits — the launch
    /// sequence needs the store before it can publish the coordinator (F10 in
    /// `applicationDidFinishLaunching`), so there is nothing else for the main thread to do.
    ///
    /// `work` is not stopped when the wait gives up; a `ModelContainer` open cannot be cancelled.
    /// It runs on, and its result is dropped. If it is a migration that would have finished, it
    /// either finishes in the background — the next launch then opens the migrated store — or is
    /// ended with the process at quit, which is what force-quitting a launch frozen on the same
    /// migration did before this bound existed.
    static func resultWithin<T: Sendable>(
        _ timeout: Duration, _ work: @escaping @Sendable () -> T?
    ) -> T? {
        let slot = ResultSlot<T>()
        let finished = DispatchSemaphore(value: 0)
        Thread.detachNewThread {
            slot.store(work())
            finished.signal()
        }
        let (seconds, attoseconds) = timeout.components
        let deadline = DispatchTime.now()
            + .nanoseconds(Int(seconds) * 1_000_000_000 + Int(attoseconds / 1_000_000_000))
        guard finished.wait(timeout: deadline) == .success else { return nil }
        return slot.value
    }

    /// Opens the on-disk store, migrating it to `SchemaV4` first if it is older; `nil` when it
    /// cannot be opened. `url` as `makeStoreContainer`'s doc describes.
    @Sendable
    static func openOnDiskContainer(url: URL?) -> ModelContainer? {
        let schema = Schema(versionedSchema: SchemaV4.self)
        return if let url {
            try? ModelContainer(
                for: schema,
                migrationPlan: SessionSchemaMigrationPlan.self,
                configurations: ModelConfiguration(schema: schema, url: url)
            )
        } else {
            try? ModelContainer(for: schema, migrationPlan: SessionSchemaMigrationPlan.self)
        }
    }

    /// The production `ModelContainer` — resolves inside the App Sandbox container (ADR-0001),
    /// no explicit URL needed. If store creation itself fails (a corrupt container directory,
    /// disk full at first launch), degrade to an in-memory container so the app still launches
    /// rather than crashing at startup — the ADR-0005 "degrade to in-memory for this session"
    /// fallback, applied at its widest point.
    ///
    /// The degradation is **reported**, never silent: an in-memory container accepts every write,
    /// so nothing downstream could otherwise tell that the Engineer's sessions are being discarded.
    /// Throws only if even the in-memory container cannot be built, which the caller handles —
    /// architecture-map §Conventions forbids `fatalError` on a recoverable path.
    ///
    /// An open that has not finished after `openTimeout` takes the same in-memory branch, so a hung
    /// migration ends in AC-11's notice instead of a launch that never completes (fix record
    /// `docs/features/settings-presets/_fixes/2026-12-19-store-open-unbounded.md`; until then this
    /// was a bare `try? ModelContainer(…)` on the main thread). `openOnDisk` is the open itself,
    /// replaceable so `StoreOpenTimeoutTests` can stand in an open that takes as long as it likes.
    ///
    /// `url` exists so tests can exercise this resolution without writing where the app would.
    /// Production passes `nil` and keeps SwiftData's default, sandbox-relative location — the
    /// AC-08 property that there is no explicit path is unchanged. A test that let the default
    /// apply wrote a real session store to `~/Library/Application Support/default.store` on the
    /// unsandboxed test host, i.e. outside any container and in a user-visible, shared-by-default
    /// location — the exact thing AC-08 forbids (review 2026-08-05 round 2, F27).
    static func makeStoreContainer(
        url: URL? = nil,
        openTimeout: Duration = storeOpenTimeout,
        openOnDisk: @escaping @Sendable (URL?) -> ModelContainer? = openOnDiskContainer
    ) throws -> ResolvedStore {
        let schema = Schema(versionedSchema: SchemaV4.self)
        let onDisk = resultWithin(openTimeout) { openOnDisk(url) }
        if let onDisk {
            return ResolvedStore(container: onDisk, isDurable: true)
        }
        let inMemory = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let fallback = try ModelContainer(
            for: schema, migrationPlan: SessionSchemaMigrationPlan.self, configurations: inMemory
        )
        return ResolvedStore(container: fallback, isDurable: false)
    }

    /// Builds both storage adapters from ONE resolved container — one physical STORE FILE, the
    /// invariant AC-12 actually cares about (not literally "no second `ModelContainer`
    /// construction anywhere" — round 15, test-adequacy found a genuinely second `ModelContainer`
    /// pointed at the SAME url still round-trips correctly, since SwiftData tolerates more than
    /// one container over one file; that mutant is arguably AC-12-compliant, so this is a
    /// wording-precision note, not an open gap). `applicationDidFinishLaunching` calls this exact
    /// function rather than constructing `SessionStore`/`SettingsStore` inline: the inline shape
    /// was correct but untested — `applicationDidFinishLaunching` itself is guarded off under the
    /// test harness (`isRunningUnitTests`) and every composition test builds its own stores and
    /// calls `wirePersistence` directly, so a future edit introducing a second container there
    /// could not have been caught by anything (review round 4, F7: mutation-verified, gate stayed
    /// green). Pulling the two-line construction out to a named, directly-callable function makes
    /// it reachable by
    /// `CompositionSettingsWiringTests.launchProductionStoreWiringSharesOnePhysicalContainer`
    /// (renamed round 14; this citation itself went stale for one round — R14's own comment still
    /// named the pre-rename `makeStoresSharesOnePhysicalContainer`, review round 15, stage-2).
    static func makeStores(from resolved: ResolvedStore) -> LaunchStores {
        LaunchStores(
            session: SessionStore(container: resolved.container), settings: SettingsStore(container: resolved.container),
            enrichment: SessionEnrichmentStore(container: resolved.container),
            worklog: WorklogStore(container: resolved.container),
            localData: LocalDataStore(container: resolved.container)
        )
    }

    /// The adapters `makeStores(from:)` builds over the one resolved container. A named tuple
    /// alias rather than a struct so existing call sites that read `.session` / `.settings` /
    /// `.enrichment` are unchanged by the fourth member (today-worklog T7) and the fifth, the reset
    /// port (app-chrome-settings T9) — over the same container, so a reset empties the one store
    /// every other adapter reads.
    typealias LaunchStores = (
        session: SessionStore, settings: SettingsStore, enrichment: SessionEnrichmentStore,
        worklog: WorklogStore, localData: LocalDataStore
    )

    /// Resolves the physical store and builds both storage adapters + the coordinator from it —
    /// the ONE place `applicationDidFinishLaunching` constructs anything store-related, so there is
    /// exactly one call site left where a second container could be introduced (review round 14,
    /// R14-AC12).
    ///
    /// **Replaces `check-single-settings-container.sh`'s build-time text scan** (rounds 5–13),
    /// which existed only because THIS sequence — `makeStoreContainer` then `makeStores` then
    /// `makePersistence`, previously inlined directly in the delegate — was unreachable by any
    /// test: `isRunningUnitTests` skips the whole `applicationDidFinishLaunching` block, and
    /// `makeStores` alone being proven single-container was not the same claim as the DELEGATE
    /// actually calling it rather than constructing a second container alongside it (`sad.md`'s
    /// own history on this, and F7). A source-text scan can only ever approximate that claim by
    /// pattern-matching the literal token `ModelContainer` — round 14 alone found it defeated by
    /// leading-dot type inference (`.init(...)` never writes the token), an in-zone `typealias`,
    /// a scope gap (`Packages/FocusCore` unscanned), and a comment-stripper/string-literal
    /// interaction, on top of the four bypasses the same round's script rewrite had just fixed.
    /// Naming this sequence and making the delegate call ONLY this closes the reachability gap
    /// directly instead: `launchProductionStoreWiringSharesOnePhysicalContainer` (in
    /// `CompositionSettingsWiringTests`) calls this SAME function — not a duplicate — with a real
    /// on-disk container at a scratch URL, then reopens that URL from wholly independent store
    /// instances to prove the session and settings writes landed in the SAME physical file. That
    /// is the actual invariant AC-12 requires, tested behaviorally: it cannot be defeated by any
    /// source-text pattern, because it does not read source text at all.
    /// `launchProductionStoreWiringThreadsDurabilityAndSettingsStoreIntoTheCoordinator` (round 15)
    /// closes the sibling gap that same test's own OMISSION left open: it discards the coordinator
    /// this function returns, so nothing had proven `storeIsDurable`/`settingsStore` are threaded
    /// through correctly rather than hardcoded — mutation-proven both ways this round.
    ///
    /// Residual, honestly — THREE gaps the retired text scan does not have a like-for-like
    /// replacement for, named explicitly rather than left implicit (review round 15, all three
    /// reviewers found at least one of these independently):
    /// 1. A future edit could still add a second, unrelated `ModelContainer` construction directly
    ///    inside `applicationDidFinishLaunching`, alongside (not replacing) its call to this
    ///    function — uncaught, the same residual every other extraction in this file already
    ///    carries (`wirePersistence`, `installAppMenu`, `handleShouldTerminate`), none of which
    ///    have ever had a dedicated guard beyond the delegate's own body staying small and
    ///    single-purpose. After this refactor that body's store-related code is one `guard let`
    ///    calling this function — there is no longer room for a second construction to slip in as
    ///    a small, easy-to-miss change the way there was in the ~40-line inline block this
    ///    replaces.
    /// 2. The retired script scanned every `.swift` file under `App/FocusBar` AND
    ///    `Packages/FocusData/Sources` — this behavioral test constrains only THIS function's own
    ///    call graph, so a second container built somewhere else entirely (e.g. inside
    ///    `SettingsWindowController.swift`, writing a copy to a shared path) is caught by nothing
    ///    today. Narrower in scope than what was retired, not merely differently-shaped.
    /// 3. Every test that calls this function passes an explicit `url:`; production always passes
    ///    `nil` (`applicationDidFinishLaunching` below), taking `makeStoreContainer`'s OTHER
    ///    branch — the one that resolves inside the App Sandbox container at SwiftData's default,
    ///    sandbox-relative location, which is what AC-12's "never a shared or user-visible
    ///    location" half is actually about. That branch is exercised by zero tests through this
    ///    function; `CompositionDegradedStoreTests.testRunWritesNoStoreToTheDefaultLocation` only
    ///    catches a LEAK to the unsandboxed test host's own default location, a related but
    ///    different property.
    @MainActor
    static func resolveLaunchStores(
        controller: SessionController, clock: any Clock, url: URL? = nil
    ) -> (
        resolved: ResolvedStore, stores: LaunchStores,
        coordinator: SessionPersistenceCoordinator
    )? {
        guard let resolved = try? makeStoreContainer(url: url) else { return nil }
        let stores = makeStores(from: resolved)
        let coordinator = makePersistence(
            controller: controller, store: stores.session, settingsStore: stores.settings,
            enrichmentStore: stores.enrichment, worklogStore: stores.worklog,
            localDataResetter: stores.localData, clock: clock,
            storeIsDurable: resolved.isDurable
        )
        return (resolved, stores, coordinator)
    }
}

/// The `@objc` target/action bridge a plain `NSMenuItem` needs (AC-01b's ⌘, command) — an
/// `NSMenuItem` cannot carry a Swift closure directly. Retained by `AppDelegate` for the app's
/// lifetime; a menu item's `target` is not itself a strong reference.
@MainActor
final class SettingsMenuTarget: NSObject {
    private let openSettings: () -> Void
    init(openSettings: @escaping () -> Void) { self.openSettings = openSettings }
    @objc func openSettingsAction() { openSettings() }
}

extension AppComposition {
    /// The app's main menu (T14, AC-01b): FocusBar has no Dock icon and no other window, so this
    /// menu exists purely to carry key equivalents — ⌘, and ⌘Q. macOS only routes a key equivalent
    /// through `NSApp.mainMenu`, there is no lower-level hook for an `.accessory` app. Setting
    /// `NSApp.mainMenu` does not itself add a Dock icon or change `activationPolicy`.
    ///
    /// ⌘Q had no item here until fix 2026-12-18-no-way-to-quit, so it did nothing. Its action is
    /// `terminate:` with no target: the responder chain delivers it to `NSApp`, which asks
    /// `applicationShouldTerminate` — the flush-before-exit path. Like ⌘, it is routed only while
    /// FocusBar is the active app; the popover's own quit control is the way out otherwise.
    @MainActor
    static func makeAppMenu(target: SettingsMenuTarget) -> NSMenu {
        let mainMenu = NSMenu()
        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu()
        appMenuItem.submenu = appMenu
        let settingsItem = NSMenuItem(
            title: "Settings…", action: #selector(SettingsMenuTarget.openSettingsAction), keyEquivalent: ","
        )
        settingsItem.keyEquivalentModifierMask = .command
        settingsItem.target = target
        appMenu.addItem(settingsItem)
        appMenu.addItem(.separator())
        let quitItem = NSMenuItem(
            title: PopoverView.quitButtonTitle, action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"
        )
        quitItem.keyEquivalentModifierMask = .command
        appMenu.addItem(quitItem)
        return mainMenu
    }

    /// Builds the target + menu bound to `windowController` and installs it as `NSApp.mainMenu`
    /// (review round 8, R8-4a): extracted from `applicationDidFinishLaunching`'s `Task` tail
    /// because nothing could reach it there — no test observed PRODUCTION performing the
    /// `NSApp.mainMenu` assignment, only tests that built their own target and called
    /// `makeAppMenu` directly (mutation-verified: deleting the delegate's whole target+assignment
    /// block left the gate green). Mirrors `wirePersistence`'s own extraction (F34) for the same
    /// reason. Returns the target so the caller can retain it — an `NSMenuItem`'s `target` is not
    /// itself a strong reference.
    @MainActor
    @discardableResult
    static func installAppMenu(windowController: SettingsWindowController) -> SettingsMenuTarget {
        let target = SettingsMenuTarget { [weak windowController] in windowController?.show() }
        NSApp.mainMenu = makeAppMenu(target: target)
        return target
    }
}

/// Resumes a continuation at most once, from whichever of two racing `Task`s gets there first.
@MainActor
private final class ResumeOnce {
    private var continuation: CheckedContinuation<Void, Never>?
    init(_ continuation: CheckedContinuation<Void, Never>) { self.continuation = continuation }
    func resume() {
        guard let continuation else { return }
        self.continuation = nil
        continuation.resume()
    }
}

/// Hands `resultWithin`'s result from the worker thread to the waiting one. The lock is what
/// makes the `@unchecked Sendable` true: the waiter can give up and return while the worker is
/// still running, so the two threads are not otherwise ordered.
private final class ResultSlot<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: T?
    func store(_ value: T?) { lock.withLock { stored = value } }
    var value: T? { lock.withLock { stored } }
}

/// Composition root and app lifecycle owner. Holds the single `SessionController` +
/// `MenuBarController` for the app's lifetime; the popover hosts `PopoverView` bound to that same
/// controller, closing the focus → overtime → break → next loop end-to-end. session-persistence
/// adds the store, the coordinator, and the sleep/wake/terminate lifecycle hooks.
@main
final class AppDelegate: NSObject, NSApplicationDelegate {

    private var controller: SessionController?
    private var menuBar: MenuBarController?
    private var persistenceCoordinator: SessionPersistenceCoordinator?
    /// The launch restore's own handle, retained so `applicationShouldTerminate` can await it
    /// before ever flushing (F45's guard 1) — discarding it, as before, left a ⌘Q free to race the
    /// restore's disk read.
    private var launchRestoreTask: Task<Void, Never>?
    /// T14: the settings side of the launch wiring, retained for the app's lifetime alongside the
    /// session side above. ONE property, not four (review round 17, test-adequacy) — see
    /// `AppComposition.LaunchTail`'s own doc for why: the four values it bundles used to be four
    /// separate `private var`s assigned by four separate statements, and dropping the last two
    /// silently broke ⌘Q-during-a-settings-commit and the ⌘, command with the whole gate green.
    private var launchTail: AppComposition.LaunchTail?
    /// Retained so the notifier stays alive for certain (review round 2, R2-F15). The only direct
    /// chain of `NotificationManager` retention before this was `coordinator.observers`' captured
    /// `notifier.observe` closure, which happens to keep the instance — and therefore the delegate
    /// `UNUserNotificationCenter` holds only WEAKLY — alive. That chain is correct but implicit; a
    /// later refactor of `coordinator.observers` to capture `[weak self]` would silently drop the
    /// notifier and, with it, the installed delegate, reopening F3 with no compiler error. Holding
    /// the actual returned value here removes the dependency on that implicit chain entirely.
    private var notificationAndSound: AppComposition.NotificationAndSound?

    /// When `applicationDidFinishLaunching` returned — after its synchronous store open — what tells
    /// the launch's own activation from a later switch-in (`AppComposition.isLaunchActivation`,
    /// spec AC-06b). `nil` until then, which counts as the launch's own.
    private var launchedAt: ContinuousClock.Instant?

    /// The Dock choice is read and applied here, before the run loop and before the store opens,
    /// so a launch at login with the icon on shows the icon and nothing else: applying a policy
    /// does not activate the app or open a window (app-chrome-settings AC-06b, ADR-0001/0006).
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        let presentation = AppComposition.launchPresentation(
            storedShowsDockIcon: UserDefaultsAppChromePreferences(defaults: .standard).showsDockIcon,
            isRunningUnitTests: isRunningUnitTests
        )
        ApplicationPresentation(application: app).apply(presentation)
        app.run()
    }

    /// True when this process is hosting the unit-test bundle rather than serving an Engineer.
    ///
    /// `App/FocusBarTests` is a hosted bundle, so `xcodebuild test` launches this app and runs
    /// this delegate. Unsandboxed under the test harness, the production store then resolved to
    /// SwiftData's default location and `make test` wrote a real session store to
    /// `~/Library/Application Support/default.store` — outside any container, in a user-visible
    /// path shared with every other app that takes the default (review 2026-08-05 round 2, F27).
    /// The shipped app is signed and sandboxed, so it never resolved there; this is a
    /// test-harness artifact, but it is still session data written where AC-08 says none goes.
    /// Only the harness-set environment variable. `NSClassFromString("XCTestCase") != nil` was also
    /// checked here, but that is a property of the loaded image rather than of the harness: were
    /// XCTest ever present in a shipped process, the app would launch with no store, no restore and
    /// no exit flush — and could not say so, because `markStoreNotDurable` and the AC-10 notice sit
    /// inside the block being skipped. `xcodebuild test` always sets this variable, so the extra
    /// clause bought nothing (review 2026-08-05 round 3, F41).
    private static var isRunningUnitTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Recorded on the way out, after the synchronous store open below, which can hold the main
        // thread for up to `storeOpenTimeout`. The launch's own activation is delivered only once
        // this method returns, so stamping on the way in let a slow open — a migration, a busy disk
        // — use up the whole launch window first (review 2026-12-19 round 2, R2-1).
        defer { launchedAt = .now }
        // One clock for the engine and for the coordinator's unsaved-completion stamp.
        let clock = SystemClock()
        // The stored format, read before the store opens; the test host draws today's look rather
        // than the developer's own choice (see `AppComposition.launchPresentation`).
        let titleFormat = Self.isRunningUnitTests
            ? .default
            : UserDefaultsAppChromePreferences(defaults: .standard).menuBarTitleFormat
        let (controller, menuBar) = AppComposition.makeMenuBar(clock: clock, titleFormat: titleFormat)
        self.controller = controller
        self.menuBar = menuBar

        // The tests construct their own controllers, coordinators and stores; the host app's
        // instance would only race them for the store while writing where it should not.
        guard !Self.isRunningUnitTests else { return }

        // If even the in-memory fallback cannot be built the process cannot persist anything at
        // all; the timer still runs, so launch the menu bar without persistence rather than crash.
        //
        // THIS CALL SITE is the actual reachable production caller AC-12 requires stay
        // single-container (review round 14, R14-AC12; history: round 4 F7, rounds 5–13's
        // `check-single-settings-container.sh` text scan, retired this round): `isRunningUnitTests`
        // guards this whole block off under `xcodebuild test` (see the guard a few lines above), so
        // nothing exercises `applicationDidFinishLaunching` directly — but `resolveLaunchStores`
        // itself now IS the whole store-construction sequence, and
        // `CompositionSettingsWiringTests.launchProductionStoreWiringSharesOnePhysicalContainer`
        // calls this exact function (not a duplicate) and proves, behaviorally, that it shares one
        // physical file; a sibling test in the same suite proves it threads `storeIsDurable`/
        // `settingsStore` into the coordinator it returns too (review round 15). See that
        // function's own doc for the three residuals this still doesn't cover.
        guard let (_, stores, coordinator) = AppComposition.resolveLaunchStores(controller: controller, clock: clock) else { return }
        // T14: `wirePersistence` is now `async` (the settings load must complete before
        // `SettingsController` exists), so the rest of launch wiring runs inside a Task — the menu
        // bar above is already up, and this still lands before the Engineer can plausibly act (the
        // same "before it can be acted on" guarantee `restore()` already has).
        //
        // The coordinator itself is published to `persistenceCoordinator` synchronously, BEFORE the
        // Task below and its first `await`: `applicationShouldTerminate` guards on
        // `persistenceCoordinator == nil` to decide whether there is anything to flush, and a
        // build-then-publish-later ordering left a window — a ⌘Q landing between launch and the
        // Task's first suspension — where that guard saw `nil` and returned `.terminateNow`
        // immediately, skipping both the restore wait and `flushBeforeExit()` (review 2026-08-22,
        // F10). Publishing first closes it: the guard sees a real coordinator throughout.
        self.persistenceCoordinator = coordinator
        // T14: registers NotificationManager + SoundPlayer as coordinator observers — synchronously,
        // before the restore task below (and therefore before any tick can possibly fire), so
        // neither can ever miss a live completion.
        let notificationAndSound = AppComposition.wireNotificationAndSound(
            coordinator: coordinator, controller: controller, enrichmentStore: stores.enrichment,
            soundPlayer: NSSoundPlayer()
        )
        self.notificationAndSound = notificationAndSound
        AppComposition.markNotificationResponsesAsOwnActivations(
            notifier: notificationAndSound.notifier, menuBar: menuBar
        )
        // The restore task itself is ALSO built and published synchronously here, before any
        // `await` — not only inside `wirePersistence` once it eventually returns (review round 2,
        // G5): `wirePersistence` is `async` (it awaits the settings-load read), so a ⌘Q landing
        // during that read used to still find `launchRestoreTask == nil`, a narrower version of the
        // same race F10 closed for the coordinator above.
        // The note-prompt upgrade boundary is established INSIDE this task, before `restore()` runs
        // — a happens-before edge, not a call order across two sibling Tasks (review round 4,
        // R4-F1). See `makeLaunchRestoreTask`'s own doc for why the previous shape was a scheduling
        // accident that no test could observe.
        //
        // `makeLaunchRestoreTask` returns the note-prompt model it established the boundary through,
        // and that same value is handed to `completeLaunchWiring` below (review round 5, R5-F1).
        // Round 4 let each side build its own model; the "once, ever" guard is per-instance, so both
        // passed it and the boundary was established twice — landing on the same id only because the
        // store happened to serve the second history read before `restore()`'s write.
        let launchRestore = AppComposition.makeLaunchRestoreTask(
            coordinator: coordinator,
            sessionStore: stores.session,
            enrichmentStore: stores.enrichment,
            notePromptBoundaryStore: UserDefaults.standard
        )
        self.launchRestoreTask = launchRestore.task
        Task { @MainActor in
            // Durability and the settings store are not passed here: they live in `coordinator`,
            // threaded by `resolveLaunchStores` (covered by
            // `CompositionSettingsWiringTests.launchProductionStoreWiringThreadsDurabilityAndSettingsStoreIntoTheCoordinator`).
            // Until round 7 this call also took `store:`/`settingsStore:`/`storeIsDurable:`, which
            // were dead here — consumed only by `wirePersistence`'s build-a-coordinator branch, which
            // no longer exists (R7-F1).
            //
            // ONE call, ONE assignment (review round 17, test-adequacy) — see `LaunchTail`'s own
            // doc: four separate assignments here used to let two be silently dropped with the
            // whole gate green.
            self.launchTail = await AppComposition.completeLaunchWiring(
                controller: controller,
                menuBar: menuBar,
                coordinator: coordinator,
                launchRestore: launchRestore,
                enrichmentStore: stores.enrichment,
                todayModel: AppComposition.makeTodayModel(coordinator: coordinator, clock: clock),
                appChrome: AppComposition.AppChromeDependencies(
                    preferences: UserDefaultsAppChromePreferences(defaults: .standard),
                    loginItem: SystemLoginItem(),
                    presentation: ApplicationPresentation(application: NSApplication.shared)
                ),
                globalShortcuts: .system(),
                welcome: .system(notifications: notificationAndSound.notifier)
            )
        }
    }

    /// A Dock-icon click, or opening FocusBar again from Finder, Launchpad or Spotlight
    /// (app-chrome-settings AC-06, AC-17). Returns `false`: FocusBar shows its own window, or
    /// nothing before launch has finished, rather than letting AppKit reopen an untitled one.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        // macOS sends no reopen for the launch itself, so a reopen is never the start's activation.
        respondToActivation(.reopen, isLaunchActivation: false)
        return false
    }

    /// A switch-in with the app switcher — or any other activation, which the rule tells apart
    /// (app-chrome-settings AC-06, ADR-0006).
    func applicationDidBecomeActive(_ notification: Notification) {
        // Spec AC-04: returning to FocusBar re-reads open at login, so an open window never shows a
        // state changed meanwhile in System Settings — only while that window is open.
        AppComposition.refreshLoginItemOnBecomingActive(
            launchTail?.appChromeModel, settingsWindowController: launchTail?.settingsWindowController,
            menuBar: menuBar)
        // The settings-window decision waits one short beat: a click on a FocusBar notification
        // activates the app, and its response — which marks that activation as FocusBar's own —
        // is not ordered before this callback (see `AppComposition.activationSettleDelay`).
        let isLaunchActivation = AppComposition.isLaunchActivation(now: .now, launchedAt: launchedAt)
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: AppComposition.activationSettleDelay)
            self?.respondToActivation(.becameActive, isLaunchActivation: isLaunchActivation)
        }
    }

    /// `@MainActor` explicitly: the two delegate methods above inherit it from
    /// `NSApplicationDelegate`, a private helper does not.
    @MainActor
    private func respondToActivation(_ event: ActivationEvent, isLaunchActivation: Bool) {
        let app = NSApplication.shared
        var showSettings: (@MainActor () -> Void)?
        if let settingsWindowController = launchTail?.settingsWindowController {
            showSettings = { settingsWindowController.show() }
        }
        AppComposition.handleActivation(
            event,
            presentation: AppPresentation(activationPolicy: app.activationPolicy()),
            menuBar: menuBar,
            // Only windows that can be main count: the settings window can, while the status-bar
            // and popover windows cannot, so an open popover is not a "FocusBar window" here.
            hasVisibleWindow: app.windows.contains { $0.isVisible && $0.canBecomeMain },
            isLaunchActivation: isLaunchActivation,
            showSettings: showSettings,
            bringWelcomeForward: AppComposition.welcomeForward(launchTail?.welcomePresenter)
        )
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        AppComposition.handleShouldTerminate(
            coordinator: persistenceCoordinator,
            launchRestoreTask: launchRestoreTask,
            settingsWindowController: launchTail?.settingsWindowController,
            globalShortcuts: launchTail?.globalShortcuts
        ) { success in
            NSApp.reply(toApplicationShouldTerminate: success)
        }
    }
}
