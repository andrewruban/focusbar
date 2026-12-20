import Testing
import AppKit
import SwiftData
import FocusCore
import FocusData
@testable import FocusBar

/// app-chrome-settings T13 — the flows through the composed objects (`AppComposition`), so what the
/// per-task suites prove of the parts is proven of the wiring too: the reset against an on-disk
/// store, the work the popover open must not gain, the format and Dock budgets of spec §6, and the
/// activation rules of AC-06 / AC-17 against the wired settings window.
@MainActor
@Suite(.serialized) struct AppChromeFlowTests {

    /// Preferences that count every read, for the popover-open budget.
    final class CountingAppChromePreferences: AppChromePreferenceStoring {
        private(set) var reads = 0
        private var dock = false
        private var format: MenuBarTitleFormat = .default
        var showsDockIcon: Bool {
            get { reads += 1; return dock }
            set { dock = newValue }
        }
        var menuBarTitleFormat: MenuBarTitleFormat {
            get { reads += 1; return format }
            set { format = newValue }
        }
        var globalShortcutsEnabled = true
        var welcomeFinished = false
        var holdsAnyEngineerPreference: Bool { false }
        func clearFocusBarPreferences() {
            dock = false; format = .default; globalShortcutsEnabled = true; welcomeFinished = false
        }
    }

    /// One launch over an on-disk store, with the real local-data port — or, with `gatedRemoval`,
    /// the same real removal behind `ScriptedLocalDataResetter`, so a test can act while a reset is
    /// between its confirmation and its outcome. The caller owns `dir`, so a second launch can open
    /// the same store after this one is gone.
    @MainActor
    final class Launch {
        let dir: URL
        let clock = TestClock()
        let controller: SessionController
        let menuBar: MenuBarController
        let stores: AppComposition.LaunchStores
        let container: ModelContainer
        let wiring: AppComposition.PersistenceWiring
        let login: FakeLoginItem
        let presentation: RecordingPresentation
        let preferences: ThrowawayAppChromePreferences
        /// Set only with `gatedRemoval`.
        let scriptedResetter: ScriptedLocalDataResetter?

        init(dir: URL, login state: LoginItemState = .off, gatedRemoval: Bool = false) async throws {
            self.dir = dir
            let resolved = try AppComposition.makeStoreContainer(url: dir.appendingPathComponent("store.sqlite"))
            #expect(resolved.isDurable, "sanity: the on-disk store opened, not the in-memory fallback")
            container = resolved.container
            stores = AppComposition.makeStores(from: resolved)
            let made = AppComposition.makeMenuBar(clock: clock)
            controller = made.0
            menuBar = made.1
            scriptedResetter = gatedRemoval ? ScriptedLocalDataResetter(container: container) : nil
            let coordinator = AppComposition.makePersistence(
                controller: controller, store: stores.session, settingsStore: stores.settings,
                enrichmentStore: stores.enrichment, worklogStore: stores.worklog,
                localDataResetter: scriptedResetter ?? stores.localData, clock: clock,
                storeIsDurable: resolved.isDurable
            )
            login = FakeLoginItem(reporting: state)
            presentation = RecordingPresentation()
            preferences = ThrowawayAppChromePreferences()
            wiring = await AppComposition.wirePersistenceForTesting(
                controller: controller, menuBar: menuBar,
                store: stores.session, settingsStore: stores.settings, enrichmentStore: stores.enrichment,
                storeIsDurable: resolved.isDurable, notificationCenter: NotificationCenter(),
                coordinator: coordinator, notePromptBoundaryStore: preferences.defaults,
                appChrome: .forTesting(preferences: preferences.preferences, loginItem: login, presentation: presentation)
            )
            await wiring.restored.value
            // The launch's welcome decision reads the store too (first-run-onboarding T10); awaited
            // here so it never runs inside a test's timed span.
            _ = await wiring.welcomeOffered.value
        }

        func recordFocus(title: String, note: String?) async throws {
            if controller.state != .idle { controller.cancel() }
            controller.start(focusDuration: .seconds(1), title: title)
            clock.advance(by: .seconds(2))
            _ = controller.tick()
            _ = controller.finishOvertime()
            await wiring.coordinator.drainPendingOperations()
            if let note, let id = try await stores.session.loadHistory().sessions.last?.id {
                _ = await wiring.coordinator.attachNote(note, to: id)
            }
        }
    }

    static func tempDir() throws -> URL {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("focusbar-app-chrome-flow-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    // MARK: Reset through the composed objects (AC-09, AC-12)

    @Test("a reset through the composed objects empties the on-disk store and the next launch is a first launch (AC-09)")
    func resetThroughCompositionOnDisk() async throws {
        let dir = try Self.tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let app = try await Launch(dir: dir, login: .on)
        defer { app.preferences.discard() }
        try await app.recordFocus(title: "alpha", note: "first")
        try await app.recordFocus(title: "beta", note: nil)
        app.wiring.appChromeModel.setFormat(.iconOnly)
        app.wiring.appChromeModel.setDockIconVisible(true)
        app.wiring.settingsController.setFocusDuration(.seconds(45 * 60))
        await app.wiring.settingsController.commitOnClose()

        #expect(await app.wiring.localDataReset.request()
                == .confirm(LocalDataCounts(sessions: 2, notes: 1, recentTaskNames: 2)))
        #expect(await app.wiring.localDataReset.confirm() == .done)

        for kind in SchemaV4.models {
            #expect(try LocalDataResetCompletenessTests.count(kind, in: app.container) == 0, "\(kind) still has rows")
        }
        #expect(app.controller.state == .idle)
        #expect(app.menuBar.titleFormat == .default)
        #expect(app.menuBar.statusItem.button?.attributedTitle.string
                == TitleFormatter.attributedTitle(for: .idle, format: .default).string)
        #expect(app.presentation.applied.last == .agent)
        #expect(!app.preferences.preferences.showsDockIcon)
        #expect(app.preferences.preferences.menuBarTitleFormat == .default)
        #expect(app.login.reportedState == .off)
        #expect(app.wiring.settingsFormModel.focusText
                == RhythmDurationValidator.minutesText(RhythmPreset.deepWork.focusDuration))

        // A session can start again, and what it records is the only thing in the store.
        try await app.recordFocus(title: "gamma", note: nil)
        #expect(try await app.stores.localData.localDataCounts()
                == LocalDataCounts(sessions: 1, notes: 0, recentTaskNames: 1))
    }

    @Test("a settings commit held by the reset and discarded leaves the session on the first-launch rhythm (AC-15)")
    func heldSettingsCommitIsNotAppliedAfterTheReset() async throws {
        let dir = try Self.tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let app = try await Launch(dir: dir, gatedRemoval: true)
        defer { app.preferences.discard() }
        let resetter = try #require(app.scriptedResetter)
        let firstLaunch = SessionPersistenceCoordinator.firstLaunchSettings
        app.wiring.settingsController.setFocusDuration(.seconds(45 * 60))
        await resetter.armRemovalGate()

        let confirming = Task { await app.wiring.localDataReset.confirm() }
        #expect(await eventually { await resetter.isRemovalHeld })
        // The window closes while the store is being emptied: its commit reaches the hold.
        let closing = Task { await app.wiring.settingsController.commitOnClose() }
        #expect(await eventually { app.wiring.coordinator.heldLocalDataResetWriteCount == 1 })
        await resetter.releaseRemoval()

        #expect(await confirming.value == .done)
        #expect(await closing.value, "a discarded write reports success — no banner for it")
        #expect(app.controller.lastAppliedSettings == firstLaunch,
                "the discarded edit must not become the rhythm the next session runs on")
        #expect(try LocalDataResetCompletenessTests.count(StoredSettings.self, in: app.container) == 0)
        #expect(app.wiring.settingsFormModel.focusText == RhythmDurationValidator.minutesText(firstLaunch.focusDuration))
    }

    @Test("the next launch over the reset store loads the first-launch rhythm and no history (AC-09)")
    func relaunchAfterResetIsAFirstLaunch() async throws {
        let dir = try Self.tempDir()
        do {
            let app = try await Launch(dir: dir)
            defer { app.preferences.discard() }
            try await app.recordFocus(title: "alpha", note: "kept?")
            app.wiring.settingsController.setFocusDuration(.seconds(45 * 60))
            await app.wiring.settingsController.commitOnClose()
            #expect(await app.wiring.localDataReset.confirm() == .done)
        }
        let resolved = try AppComposition.makeStoreContainer(url: dir.appendingPathComponent("store.sqlite"))
        defer { try? FileManager.default.removeItem(at: dir) }
        let stores = AppComposition.makeStores(from: resolved)
        let coordinator = SessionPersistenceCoordinator(store: stores.session, settingsStore: stores.settings)
        #expect(await coordinator.loadSettingsAtLaunch() == SessionPersistenceCoordinator.firstLaunchSettings)
        #expect(try await stores.session.loadHistory().sessions.isEmpty)
        #expect(try await stores.session.loadLiveSnapshot() == nil)
    }

    // MARK: Popover-open budget (spec §6)

    @Test("opening the popover reads no preference, queries no login state and counts no local data (spec §6)")
    func popoverOpenAddsNoWork() async throws {
        let container = try makeWorklogTestContainer()
        let (controller, menuBar) = AppComposition.makeMenuBar(clock: TestClock())
        let resetter = ScriptedLocalDataResetter(container: container)
        let session = SessionStore(container: container)
        let enrichment = SessionEnrichmentStore(container: container)
        let coordinator = AppComposition.makePersistence(
            controller: controller, store: session, settingsStore: SettingsStore(container: container),
            enrichmentStore: enrichment, worklogStore: WorklogStore(container: container),
            localDataResetter: resetter, clock: TestClock(), storeIsDurable: true
        )
        let preferences = CountingAppChromePreferences()
        let login = FakeLoginItem()
        let wiring = await AppComposition.wirePersistenceForTesting(
            controller: controller, menuBar: menuBar, store: session, enrichmentStore: enrichment,
            storeIsDurable: true, notificationCenter: NotificationCenter(), coordinator: coordinator,
            notePromptBoundaryStore: FakeNotePromptBoundaryStoring(),
            appChrome: .forTesting(preferences: preferences, loginItem: login)
        )
        await wiring.restored.value
        // Launch work, not the popover's: on this fresh store the launch shows the welcome, whose
        // opening snapshot reads open at login once (first-run-onboarding T10). Awaited before the
        // counts are taken, as the restore is.
        #expect(await wiring.welcomeOffered.value, "sanity: a fresh store is a first launch")
        let readsBefore = preferences.reads
        let queriesBefore = login.stateQueries
        let countsBefore = await resetter.countCalls

        let open = try #require(menuBar.onWillShowPopover, "the wiring installs the pre-open hook")
        for _ in 0..<3 { open() }
        // The hook's own work runs on a main-actor task; let it finish before counting.
        await wiring.coordinator.drainPendingOperations()
        try await Task.sleep(for: .milliseconds(100))

        #expect(preferences.reads == readsBefore, "0 additional preference reads")
        #expect(login.stateQueries == queriesBefore, "0 login-service queries")
        #expect(await resetter.countCalls == countsBefore, "0 local-data counts")
    }

    // MARK: Format and Dock budgets (spec §6; AC-05, AC-07, AC-08)

    @Test("a format change is on the status item before the choice returns — no clock advance (AC-07, spec §6 ≤ 1 s)")
    func formatChangeIsImmediate() async throws {
        let dir = try Self.tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let app = try await Launch(dir: dir)
        defer { app.preferences.discard() }
        app.controller.start(focusDuration: .seconds(25 * 60), title: nil)
        let state = app.controller.state
        for format in [MenuBarTitleFormat.timeOnly, .iconOnly, .iconAndTime] {
            app.wiring.appChromeModel.setFormat(format)
            // Read with the injected clock unmoved and no await since the choice: 0 s elapsed.
            #expect(app.menuBar.statusItem.button?.attributedTitle.string
                    == TitleFormatter.attributedTitle(for: state, format: format).string, "\(format)")
        }
    }

    @Test("the assistive value is the same in every format chosen through the section (AC-08)")
    func accessibilityParityThroughTheSection() async throws {
        let dir = try Self.tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let app = try await Launch(dir: dir)
        defer { app.preferences.discard() }
        app.controller.start(focusDuration: .seconds(1), title: nil)
        app.clock.advance(by: .seconds(65))
        _ = app.controller.tick()
        #expect(TimerStateCase(app.controller.state) == .overtime)
        // The item follows the state through Observation, a hop after the tick; choosing the format
        // already in effect re-syncs nothing, so wait for the item to have caught up first.
        let expected = TitleFormatter.accessibilityValue(for: app.controller.state)
        #expect(await eventually { app.menuBar.statusItem.button?.accessibilityValue() as? String == expected })
        var values: Set<String> = []
        for format in MenuBarTitleFormat.allCases {
            app.wiring.appChromeModel.setFormat(format)
            values.insert(app.menuBar.statusItem.button?.accessibilityValue() as? String ?? "<none>")
        }
        #expect(values == [expected], "\(values)")
    }

    @Test("the Dock choice has switched the app's presentation before it returns (AC-05, spec §6)")
    func dockSwitchAppliedBeforeReturn() async throws {
        let app = NSApplication.shared
        let original = app.activationPolicy()
        defer { _ = app.setActivationPolicy(original) }
        let dir = try Self.tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let launch = try await Launch(dir: dir)
        defer { launch.preferences.discard() }
        let model = AppChromeSettingsModel(
            preferences: launch.preferences.preferences, loginItem: launch.login,
            presentation: ApplicationPresentation(application: app))

        model.setDockIconVisible(true)
        #expect(app.activationPolicy() == .regular)
        model.setDockIconVisible(false)
        #expect(app.activationPolicy() == .accessory)
    }

    @Test("becoming active re-reads open at login only while the settings window is open (AC-04, spec §6)")
    func becomingActiveRefreshesLoginOnlyWithTheWindowOpen() async throws {
        let dir = try Self.tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let app = try await Launch(dir: dir)
        defer { app.preferences.discard() }
        let window = app.wiring.settingsWindowController
        window.activateApp = {}
        defer { window.window?.close() }

        let refresh = {
            AppComposition.refreshLoginItemOnBecomingActive(
                app.wiring.appChromeModel, settingsWindowController: window, menuBar: app.menuBar)
        }
        let closed = app.login.stateQueries
        refresh()
        #expect(app.login.stateQueries == closed, "no window open")

        window.show()
        app.login.reportedState = .on
        let open = app.login.stateQueries
        refresh()
        #expect(app.login.stateQueries == open + 1)
        #expect(app.wiring.appChromeModel.loginItemState == .on)

        // A click on the menu-bar item with the window open behind another app (round 2, R2-4):
        // opening the popover adds no query, and the mark is left for the activation rule.
        app.menuBar.markOwnActivation()
        let clicked = app.login.stateQueries
        refresh()
        #expect(app.login.stateQueries == clicked, "the popover open adds no login query (spec §6)")
        #expect(app.menuBar.hasOwnClickMark, "the mark is not spent here")
    }

    // MARK: Activation (AC-06, AC-17)

    @Test("reopening FocusBar, or switching to it with the Dock icon shown and no window open, opens the wired settings window (AC-06, AC-17)")
    func activationOpensTheWiredSettingsWindow() async throws {
        let dir = try Self.tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let app = try await Launch(dir: dir)
        defer { app.preferences.discard() }
        let window = app.wiring.settingsWindowController
        window.activateApp = {}
        defer { window.window?.close() }
        let show: @MainActor () -> Void = { window.show() }

        #expect(AppComposition.handleActivation(
            .reopen, presentation: .agent, menuBar: app.menuBar, hasVisibleWindow: false, isLaunchActivation: false,
            showSettings: show, bringWelcomeForward: nil))
        #expect(window.window?.isVisible == true, "AC-17: a reopen shows the window even without the Dock icon")
        window.window?.orderOut(nil)

        #expect(AppComposition.handleActivation(
            .becameActive, presentation: .regular, menuBar: app.menuBar, hasVisibleWindow: false, isLaunchActivation: false,
            showSettings: show, bringWelcomeForward: nil))
        #expect(window.window?.isVisible == true, "AC-06: a switch-in with no window open shows it")
        window.window?.orderOut(nil)

        #expect(!AppComposition.handleActivation(
            .becameActive, presentation: .regular, menuBar: app.menuBar, hasVisibleWindow: false, isLaunchActivation: true,
            showSettings: show, bringWelcomeForward: nil), "AC-06b: the activation that comes with FocusBar's own start opens nothing")
        #expect(window.window?.isVisible == false)

        app.menuBar.markOwnActivation()
        #expect(!AppComposition.handleActivation(
            .becameActive, presentation: .regular, menuBar: app.menuBar, hasVisibleWindow: false, isLaunchActivation: false,
            showSettings: show, bringWelcomeForward: nil),
            "FocusBar's own click does not open the window")
        #expect(window.window?.isVisible == false)
    }
}
