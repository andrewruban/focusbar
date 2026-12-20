import Testing
import Foundation
import FocusCore
import FocusData
@testable import FocusBar

/// T12 — global-hotkeys AC-09, AC-11, AC-12: the launch wiring claims the combinations only after
/// the restore, the quit path releases them, a reset turns them back on, and a launch with an
/// unreachable store still claims them.
@MainActor
@Suite("Global shortcuts: composition (AC-09, AC-11, AC-12)", .serialized, .timeLimit(.minutes(2)))
struct GlobalShortcutCompositionTests {

    /// A launch over an in-memory store whose restore task the test releases by hand.
    @MainActor
    final class GatedLaunch {
        let registrar = RecordingShortcutRegistrar()
        let preferences = ThrowawayAppChromePreferences()
        let controller: SessionController
        let wiring: AppComposition.PersistenceWiring
        private let gate = RestoreGate()

        init(storeIsDurable: Bool = true, prepare: (UserDefaultsAppChromePreferences) -> Void = { _ in }) async throws {
            prepare(preferences.preferences)
            let store = SessionStore(container: try makeTestContainer())
            let (controller, menuBar) = AppComposition.makeMenuBar(clock: TestClock())
            self.controller = controller
            let coordinator = AppComposition.makePersistence(
                controller: controller, store: store, settingsStore: nil,
                enrichmentStore: NoOpSessionEnrichmentStoring(), worklogStore: UnavailableWorklogStore(),
                localDataResetter: UnavailableLocalDataResetter(), clock: SystemClock(), storeIsDurable: storeIsDurable
            )
            let gate = self.gate
            let restore = Task { @MainActor in
                await gate.wait()
                await coordinator.restore()
            }
            wiring = await AppComposition.wirePersistenceForTesting(
                controller: controller, menuBar: menuBar, store: store,
                enrichmentStore: NoOpSessionEnrichmentStoring(), storeIsDurable: storeIsDurable,
                notificationCenter: NotificationCenter(), coordinator: coordinator, restoreTask: restore,
                notePromptBoundaryStore: FakeNotePromptBoundaryStoring(),
                appChrome: .forTesting(preferences: preferences.preferences),
                globalShortcuts: .forTesting(registrar: registrar)
            )
        }

        func releaseRestore() { gate.open() }
    }

    /// Holds the restore until `open()`, whichever of the two runs first.
    @MainActor
    final class RestoreGate {
        private var isOpen = false
        private var waiter: CheckedContinuation<Void, Never>?
        func wait() async {
            if isOpen { return }
            await withCheckedContinuation { waiter = $0 }
        }
        func open() {
            isOpen = true
            waiter?.resume()
            waiter = nil
        }
    }

    @Test("no combination is claimed before the launch restore finishes; both are claimed after")
    func claimWaitsForTheRestore() async throws {
        let launch = try await GatedLaunch()
        defer { launch.preferences.discard() }
        try await Task.sleep(for: .milliseconds(50))
        #expect(launch.registrar.held.isEmpty, "claimed while the restore was still running")
        launch.releaseRestore()
        await launch.wiring.globalShortcutsClaimed.value
        #expect(launch.registrar.held == Set(GlobalShortcut.allCases))
    }

    @Test("a saved off is honoured at launch: nothing is claimed")
    func savedOffClaimsNothing() async throws {
        let launch = try await GatedLaunch { $0.globalShortcutsEnabled = false }
        defer { launch.preferences.discard() }
        launch.releaseRestore()
        await launch.wiring.globalShortcutsClaimed.value
        #expect(launch.registrar.held.isEmpty)
    }

    @Test("a launch whose store could not be opened still claims both (AC-12)")
    func unreachableStoreStillClaims() async throws {
        let launch = try await GatedLaunch(storeIsDurable: false)
        defer { launch.preferences.discard() }
        launch.releaseRestore()
        await launch.wiring.globalShortcutsClaimed.value
        #expect(launch.registrar.held == Set(GlobalShortcut.allCases))
    }

    @Test("the quit path releases both before it replies")
    func terminateReleases() async throws {
        let launch = try await GatedLaunch()
        defer { launch.preferences.discard() }
        launch.releaseRestore()
        await launch.wiring.globalShortcutsClaimed.value
        let reply = AppComposition.handleShouldTerminate(
            coordinator: launch.wiring.coordinator, launchRestoreTask: launch.wiring.restored,
            settingsWindowController: nil, globalShortcuts: launch.wiring.globalShortcuts
        ) { _ in }
        #expect(reply == .terminateLater)
        #expect(launch.registrar.held.isEmpty, "released synchronously, before any quit wait")
    }

    @Test("the popover's controls carry the hints the launch wired")
    func popoverHintsAreWired() async throws {
        let launch = try await GatedLaunch()
        defer { launch.preferences.discard() }
        launch.releaseRestore()
        await launch.wiring.globalShortcutsClaimed.value
        #expect(launch.wiring.globalShortcuts.isActive(.startPause))
        launch.wiring.globalShortcutsModel.setOn(false)
        #expect(!launch.wiring.globalShortcuts.isActive(.startPause))
    }

    @Test("a successful reset turns the shortcuts back on; a failed one leaves them off (AC-11)")
    func resetReappliesTheSwitch() async throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("focusbar-shortcut-reset-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let app = try await AppChromeFlowTests.Launch(dir: dir, gatedRemoval: true)
        defer { app.preferences.discard() }
        let resetter = try #require(app.scriptedResetter)
        await app.wiring.globalShortcutsClaimed.value
        let shortcuts = app.wiring.globalShortcuts
        #expect(shortcuts.isActive(.startPause) && shortcuts.isActive(.finish))

        app.wiring.globalShortcutsModel.setOn(false)
        await resetter.setFailsRemoval(true)
        #expect(await app.wiring.localDataReset.confirm() == .failed)
        #expect(!app.wiring.globalShortcutsModel.isOn, "a failed reset clears nothing")
        #expect(!shortcuts.isActive(.startPause))

        await resetter.setFailsRemoval(false)
        #expect(await app.wiring.localDataReset.confirm() == .done)
        #expect(app.wiring.globalShortcutsModel.isOn, "an open settings window shows the switch on")
        #expect(shortcuts.isActive(.startPause) && shortcuts.isActive(.finish), "claimed again, no relaunch")
    }

    /// Review F1: a quit while the launch restore is still running released nothing (nothing was
    /// held yet), then the claim task — waiting on the same restore `terminate` waits on — claimed
    /// both for the rest of the quit.
    @Test("a quit during the launch restore leaves nothing held when the restore then finishes")
    func quitBeforeTheClaimStaysReleased() async throws {
        let launch = try await GatedLaunch()
        defer { launch.preferences.discard() }
        _ = AppComposition.handleShouldTerminate(
            coordinator: launch.wiring.coordinator, launchRestoreTask: launch.wiring.restored,
            settingsWindowController: nil, globalShortcuts: launch.wiring.globalShortcuts
        ) { _ in }
        launch.releaseRestore()
        await launch.wiring.globalShortcutsClaimed.value
        #expect(launch.registrar.held.isEmpty, "the claim after the restore re-took the combinations during quit")
        launch.wiring.globalShortcutsModel.reloadFromPreferences()   // a reset finishing during quit
        #expect(launch.registrar.held.isEmpty)
    }
}
