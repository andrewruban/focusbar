import Testing
import AppKit
import FocusCore
import FocusData
@testable import FocusBar

/// first-run-onboarding T10 (ADR-0004; spec AC-01, AC-06, AC-08, AC-10, AC-13) — the welcome through
/// the composed objects: what the presenter's own suite proves with substitutes is proven here of the
/// wiring — the real coordinator over an on-disk store, the real settings window, the reset's
/// callback, and the activation routing the delegate performs.
@MainActor
@Suite(.serialized) struct WelcomeCompositionTests {

    @MainActor final class Stamp { var at: ContinuousClock.Instant? }

    /// One launch over an on-disk store in `dir`, through `completeLaunchWiring` — the function the
    /// delegate's launch tail calls — or, with `.wirePersistence`, the production function under it,
    /// for the one test that needs the reset prompt it builds. A recording welcome window, in-memory
    /// preferences and a fake login item, so nothing reaches the owner's screen, defaults or login
    /// items. The launch restore is timed: `restoreReturned` is stamped the moment it returns.
    @MainActor
    final class Launch {
        enum Route { case completeLaunchWiring, wirePersistence }

        let clock = TestClock()
        let controller: SessionController
        let menuBar: MenuBarController
        let coordinator: SessionPersistenceCoordinator
        let stores: AppComposition.LaunchStores
        let windows = RecordingWelcomeWindows()
        let notifications = FakeWelcomeNotifications()
        let preferences: InMemoryAppChromePreferences
        let login: FakeLoginItem
        let restoreReturned: Stamp
        /// Set on the `.completeLaunchWiring` route.
        let tail: AppComposition.LaunchTail?
        /// Set on the `.wirePersistence` route.
        let wiring: AppComposition.PersistenceWiring?
        private let originalMainMenu: NSMenu?

        init(dir: URL, route: Route = .completeLaunchWiring,
             preferences: InMemoryAppChromePreferences = InMemoryAppChromePreferences(),
             login state: LoginItemState = .off) async throws {
            originalMainMenu = NSApp.mainMenu
            NSApp.mainMenu = nil
            self.preferences = preferences
            login = FakeLoginItem(reporting: state)
            let made = AppComposition.makeMenuBar(clock: clock)
            controller = made.0
            menuBar = made.1
            let launch = try #require(AppComposition.resolveLaunchStores(
                controller: controller, clock: clock, url: dir.appendingPathComponent("store.sqlite")))
            #expect(launch.resolved.isDurable, "sanity: the on-disk store opened, not the in-memory fallback")
            coordinator = launch.coordinator
            stores = launch.stores
            let restore = AppComposition.makeLaunchRestoreTask(
                coordinator: coordinator, sessionStore: stores.session, enrichmentStore: stores.enrichment,
                notePromptBoundaryStore: FakeNotePromptBoundaryStoring())
            let stamp = Stamp()
            restoreReturned = stamp
            let timed = AppComposition.LaunchRestore(
                task: Task { @MainActor in
                    await restore.task.value
                    stamp.at = .now
                },
                notePrompt: restore.notePrompt)
            let appChrome = AppComposition.AppChromeDependencies.forTesting(preferences: preferences, loginItem: login)
            let welcome = AppComposition.WelcomeDependencies.forTesting(windows: windows, notifications: notifications)
            let todayModel = AppComposition.makeTodayModelForTesting(coordinator: coordinator)
            switch route {
            case .completeLaunchWiring:
                tail = await AppComposition.completeLaunchWiring(
                    controller: controller, menuBar: menuBar, coordinator: coordinator, launchRestore: timed,
                    enrichmentStore: stores.enrichment, todayModel: todayModel, appChrome: appChrome,
                    globalShortcuts: .forTesting(), welcome: welcome)
                wiring = nil
            case .wirePersistence:
                wiring = await AppComposition.wirePersistence(
                    controller: controller, menuBar: menuBar, coordinator: coordinator, launchRestore: timed,
                    enrichmentStore: stores.enrichment, todayModel: todayModel, appChrome: appChrome,
                    globalShortcuts: .forTesting(), welcome: welcome, notificationCenter: NotificationCenter())
                tail = nil
            }
        }

        var presenter: WelcomePresenter { tail?.welcomePresenter ?? wiring!.welcomePresenter }
        var settingsWindowController: SettingsWindowController {
            tail?.settingsWindowController ?? wiring!.settingsWindowController
        }
        var appChromeModel: AppChromeSettingsModel { tail?.appChromeModel ?? wiring!.appChromeModel }
        var offered: Bool { get async { await (tail?.welcomeOffered ?? wiring!.welcomeOffered).value } }

        /// A completed focus, recorded through the coordinator.
        func recordFocus() async {
            if controller.state != .idle { controller.cancel() }
            controller.start(focusDuration: .seconds(1), title: "alpha")
            clock.advance(by: .seconds(2))
            _ = controller.tick()
            _ = controller.finishOvertime()
            await coordinator.drainPendingOperations()
        }

        func tearDown() {
            settingsWindowController.window?.close()
            NSApp.mainMenu = originalMainMenu
        }
    }

    static func tempDir() throws -> URL {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("focusbar-welcome-composition-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// A first launch over `dir` that records one focus, stops the timer and ends its welcome by
    /// Skip, then is gone — leaving an on-disk store that holds a session and an idle timer, so at the
    /// next launch the store read alone decides (review 2026-12-20, F6).
    static func seedASession(in dir: URL) async throws {
        let first = try await Launch(dir: dir)
        defer { first.tearDown() }
        #expect(await first.offered, "sanity: the seeding launch was a first launch")
        await first.recordFocus()
        first.controller.cancel()
        await first.coordinator.drainPendingOperations()
        #expect(first.controller.state == .idle)
        first.windows.last?.model.skip()
        #expect(try await first.stores.session.loadHistory().sessions.count == 1)
    }

    // MARK: The launch decision (AC-01, AC-06, AC-13)

    @Test("a fresh store shows the welcome once, after the launch restore has returned, recording nothing (AC-01, AC-06)")
    func freshStoreShowsTheWelcome() async throws {
        let dir = try Self.tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let launch = try await Launch(dir: dir)
        defer { launch.tearDown() }

        #expect(await launch.offered)
        #expect(launch.windows.windows.count == 1)
        let window = try #require(launch.windows.last)
        #expect(window.shows == 1)
        #expect(launch.presenter.isOpen)
        let restored = try #require(launch.restoreReturned.at)
        let shown = try #require(window.shownAt)
        #expect(restored <= shown, "decided only once the restore had returned")
        #expect(launch.preferences.writes.isEmpty, "showing the welcome records nothing")
        #expect(window.model.opening.preset == .deepWork, "the welcome opens over the defaults in effect")
    }

    @Test("a store holding a session from an earlier version shows no welcome and changes nothing (AC-06, AC-13)")
    func storeWithDataShowsNoWelcome() async throws {
        let dir = try Self.tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try await Self.seedASession(in: dir)

        // No preferences at all — as an install from before the welcome existed holds none.
        let launch = try await Launch(dir: dir)
        defer { launch.tearDown() }
        #expect(await launch.offered == false)
        #expect(await launch.presenter.gatherFacts().storedData == .holdsARecord, "decided by the store read")
        #expect(launch.windows.windows.isEmpty)
        #expect(!launch.presenter.isOpen)
        #expect(launch.preferences.writes.isEmpty, "the decision not to show writes nothing")
        #expect(try await launch.stores.session.loadHistory().sessions.count == 1, "the session is untouched")
    }

    @Test("a store that is not durable shows no welcome (AC-06)")
    func notDurableStoreShowsNoWelcome() async throws {
        let container = try makeTestContainer()
        let (controller, menuBar) = AppComposition.makeMenuBar(clock: TestClock())
        let windows = RecordingWelcomeWindows()
        let wiring = await AppComposition.wirePersistenceForTesting(
            controller: controller, menuBar: menuBar, store: SessionStore(container: container),
            enrichmentStore: NoOpSessionEnrichmentStoring(), storeIsDurable: false,
            notificationCenter: NotificationCenter(), notePromptBoundaryStore: FakeNotePromptBoundaryStoring(),
            welcome: .forTesting(windows: windows))
        defer { wiring.settingsWindowController.window?.close() }
        #expect(await wiring.welcomeOffered.value == false)
        #expect(windows.windows.isEmpty)
    }

    // MARK: A reset brings the welcome back (AC-10)

    @Test("the reset prompt's done callback brings a fresh welcome over the defaults (AC-10)")
    func resetCallbackBringsAFreshWelcome() async throws {
        let dir = try Self.tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let launch = try await Launch(dir: dir, route: .wirePersistence)
        defer { launch.tearDown() }
        let wiring = try #require(launch.wiring)
        #expect(await launch.offered)
        let first = try #require(launch.windows.last)
        first.model.choices.showsDockIcon = true
        await first.model.start()
        #expect(launch.preferences.welcomeFinished && launch.preferences.showsDockIcon)
        await launch.recordFocus()

        guard case .confirm = await wiring.localDataReset.request() else {
            Issue.record("expected the reset to ask for confirmation"); return
        }
        #expect(await wiring.localDataReset.confirm() == .done)
        #expect(!launch.preferences.welcomeFinished, "the reset cleared the welcome record")
        // What the prompt calls once the done message is dismissed (`LocalDataResetPromptCallbackTests`).
        wiring.localDataResetPrompt.onResetDone()

        #expect(launch.windows.windows.count == 2)
        let fresh = try #require(launch.windows.last)
        #expect(fresh !== first && fresh.shows == 1)
        #expect(launch.presenter.isOpen)
        #expect(fresh.model.opening.showsDockIcon == false, "the fresh welcome snapshots the defaults")
        #expect(fresh.model.opening.preset == .deepWork)
    }

    // MARK: Activation routing (AC-08)

    @Test("while the welcome is open, a reopen brings it forward, ⌘, still opens the settings window, and once it ends a reopen shows settings again (AC-08)")
    func activationsRouteToTheOpenWelcome() async throws {
        let dir = try Self.tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let launch = try await Launch(dir: dir)
        defer { launch.tearDown() }
        #expect(await launch.offered)
        let window = try #require(launch.windows.last)
        var settingsShows = 0

        let routed = AppComposition.handleActivation(
            .reopen, presentation: .agent, menuBar: launch.menuBar, hasVisibleWindow: true,
            isLaunchActivation: false, showSettings: { settingsShows += 1 },
            bringWelcomeForward: AppComposition.welcomeForward(launch.presenter))
        #expect(routed)
        #expect(window.bringsToFront == 1)
        #expect(settingsShows == 0)

        let item = try #require(NSApp.mainMenu?.items.first?.submenu?.items.first { $0.keyEquivalent == "," })
        _ = item.target?.perform(item.action, with: item)
        #expect(launch.settingsWindowController.hasWindow, "⌘, opens the settings window with the welcome open")
        #expect(launch.presenter.isOpen, "and leaves the welcome open")

        window.model.skip()
        #expect(AppComposition.welcomeForward(launch.presenter) == nil)
        let afterwards = AppComposition.handleActivation(
            .reopen, presentation: .agent, menuBar: launch.menuBar, hasVisibleWindow: false,
            isLaunchActivation: false, showSettings: { settingsShows += 1 },
            bringWelcomeForward: AppComposition.welcomeForward(launch.presenter))
        #expect(afterwards && settingsShows == 1)
        #expect(launch.preferences.welcomeFinished)
    }

    @Test("no presenter, or a closed welcome, brings nothing forward")
    func welcomeForwardIsNilWhenClosed() async throws {
        #expect(AppComposition.welcomeForward(nil) == nil)
        let dir = try Self.tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try await Self.seedASession(in: dir)
        let launch = try await Launch(dir: dir)
        defer { launch.tearDown() }
        #expect(await launch.offered == false)
        #expect(AppComposition.welcomeForward(launch.presenter) == nil)
    }

    // MARK: A choice that did not take effect (spec §1, AC-02)

    @Test("Start with open at login refused opens the wired settings window, showing macOS's refusal")
    func refusedLoginOpensSettingsWithTheMessage() async throws {
        let dir = try Self.tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let launch = try await Launch(dir: dir)
        defer { launch.tearDown() }
        #expect(await launch.offered)
        launch.login.refusesRegister = true
        let window = try #require(launch.windows.last)
        window.model.choices.opensAtLogin = true
        await window.model.start()

        #expect(!launch.presenter.isOpen)
        #expect(launch.preferences.welcomeFinished)
        #expect(launch.settingsWindowController.hasWindow, "the settings window opened")
        #expect(launch.appChromeModel.loginItemMessage == AppChromeSettingsModel.registerRefusedMessage,
                "the refusal survives the window's re-read of the login item")
    }
}
