import Testing
import AppKit
import SwiftUI
import SwiftData
import FocusCore
import FocusData
@testable import FocusBar

/// app-chrome-settings T12 — the "App" settings section, the reset's alerts and their wiring. The
/// section is tested through what `body` hands each control (its bindings and flags), not by
/// clicking hosted controls: on this host a hosted checkbox is not a control (`HostedToggleBridging`).
@MainActor
@Suite(.serialized) struct AppChromeSectionTests {

    /// Records every alert and answers the confirmation as scripted.
    @MainActor
    final class FakeResetAlerts: ResetAlertPresenting {
        var confirms = false
        private(set) var confirmations: [LocalDataCounts] = []
        private(set) var messages: [(title: String, message: String)] = []
        /// What `isBusy` read while an alert was up.
        private(set) var busyWhileShown: [Bool] = []
        weak var prompt: LocalDataResetPrompt?

        func confirmReset(counts: LocalDataCounts) async -> Bool {
            confirmations.append(counts)
            busyWhileShown.append(prompt?.isBusy ?? false)
            return confirms
        }

        func inform(title: String, message: String) async {
            messages.append((title, message))
            busyWhileShown.append(prompt?.isBusy ?? false)
        }
    }

    static func section(login: LoginItemState = .off) -> (AppChromeSectionView, FakeLoginItem, RecordingPresentation, ThrowawayAppChromePreferences) {
        let throwaway = ThrowawayAppChromePreferences()
        let login = FakeLoginItem(reporting: login)
        let presentation = RecordingPresentation()
        let model = AppChromeSettingsModel(preferences: throwaway.preferences, loginItem: login, presentation: presentation)
        model.refreshLoginItem()
        let container = try! makeWorklogTestContainer()
        let coordinator = SessionPersistenceCoordinator(store: SessionStore(container: container))
        let controller = SessionController(clock: TestClock())
        let settings = SettingsController(loaded: SessionPersistenceCoordinator.firstLaunchSettings)
        let enrichment = SessionEnrichmentStore(container: container)
        let reset = LocalDataReset(
            controller: controller, coordinator: coordinator, preferences: throwaway.preferences,
            owners: .init(
                settingsController: settings, settingsForm: SettingsFormModel(controller: settings),
                sound: NotificationSoundSettingsModel(
                    enrichmentStore: enrichment, notificationCenter: FakeMuteNotificationCentering(),
                    coordinator: coordinator),
                worklog: WorklogSettingsModel(coordinator: coordinator),
                notePrompt: NotePromptModel(
                    sessionStore: SessionStore(container: container), enrichmentStore: enrichment,
                    coordinator: coordinator, boundaryStore: throwaway.defaults),
                appChrome: model, globalShortcuts: nil))
        let prompt = LocalDataResetPrompt(reset: reset, alerts: FakeResetAlerts(), onResetDone: {})
        return (AppChromeSectionView(section: AppChromeSection(model: model, resetPrompt: prompt)), login, presentation, throwaway)
    }

    // MARK: The section

    @Test("open at login shows on only when macOS reports on; approval needed has its text and action (AC-01, AC-02)")
    func openAtLoginReflectsMacOS() {
        let (on, _, _, onPrefs) = Self.section(login: .on)
        defer { onPrefs.discard() }
        #expect(on.openAtLoginBinding.wrappedValue)
        #expect(!on.showsApprovalNeeded)

        let (waiting, login, _, prefs) = Self.section(login: .approvalNeeded)
        defer { prefs.discard() }
        #expect(!waiting.openAtLoginBinding.wrappedValue, "approval needed is not shown as on")
        #expect(waiting.showsApprovalNeeded)
        #expect(AppChromeSectionView.approvalNeededText.contains("waiting for your approval"))
        #expect(AppChromeSectionView.approvalNeededText.contains("System Settings › General › Login Items"))
        waiting.section.model.openLoginItemsSettings()
        #expect(login.openSettingsCalls == 1)

        login.stateAfterRegister = .on
        waiting.openAtLoginBinding.wrappedValue = true
        #expect(login.registerCalls == 1)
        #expect(waiting.openAtLoginBinding.wrappedValue)
    }

    @Test("a refused change shows macOS's state and its message (AC-03)")
    func refusedLoginChangeShowsTheMessage() {
        let (view, login, _, prefs) = Self.section(login: .off)
        defer { prefs.discard() }
        login.refusesRegister = true
        view.openAtLoginBinding.wrappedValue = true
        #expect(!view.openAtLoginBinding.wrappedValue)
        #expect(view.section.model.loginItemMessage == AppChromeSettingsModel.registerRefusedMessage)
    }

    @Test("the Dock toggle and the format picker act through the model; each narrower format says what it hides (AC-05, AC-07)")
    func dockAndFormat() {
        let (view, _, presentation, prefs) = Self.section()
        defer { prefs.discard() }
        view.dockIconBinding.wrappedValue = true
        #expect(view.dockIconBinding.wrappedValue)
        #expect(presentation.applied.last == .regular)
        #expect(prefs.preferences.showsDockIcon)

        #expect(view.formatDescription == nil, "icon and time hides nothing")
        view.formatBinding.wrappedValue = .timeOnly
        #expect(prefs.preferences.menuBarTitleFormat == .timeOnly)
        #expect(view.formatDescription?.contains("which phase") == true)
        view.formatBinding.wrappedValue = .iconOnly
        #expect(view.formatDescription?.contains("the time") == true)
        #expect(MenuBarTitleFormat.allCases.map(AppChromeSectionView.title(for:)) == ["Icon and time", "Time only", "Icon only"])
    }

    @Test("the section renders in the settings window when it is given, and not otherwise")
    func sectionRendersOnlyWhenGiven() {
        let (view, _, _, prefs) = Self.section()
        defer { prefs.discard() }
        let settings = SettingsController(loaded: SessionPersistenceCoordinator.firstLaunchSettings)
        let controller = SessionController(clock: TestClock())
        func height(_ appChrome: AppChromeSection?) -> CGFloat {
            let host = NSHostingView(rootView: SettingsView(
                model: SettingsFormModel(controller: settings), sessionController: controller,
                storedRhythmAtLaunch: settings.stagedSettings, persistence: nil,
                notificationSoundModel: nil, worklogModel: nil, appChrome: appChrome, globalShortcuts: nil))
            host.layout()
            return host.fittingSize.height
        }
        #expect(height(view.section) > height(nil))
    }

    // MARK: The confirmation alert (AC-09, AC-10)

    @Test("Cancel is the default button and takes Return; Reset has no key equivalent; zeros are shown (AC-09)")
    func confirmationAlertDefaultsToCancel() {
        let alert = SystemResetAlerts.makeConfirmationAlert(counts: LocalDataCounts(sessions: 0, notes: 0, recentTaskNames: 0))
        #expect(alert.buttons.map(\.title) == [SystemResetAlerts.cancelButtonTitle, SystemResetAlerts.resetButtonTitle])
        #expect(alert.buttons[0].keyEquivalent == "\r", "Return alone cancels")
        #expect(alert.buttons[1].keyEquivalent == "", "no key alone confirms")
        #expect(alert.buttons[1].hasDestructiveAction)
        #expect(alert.informativeText.contains("0 recorded sessions"))
        #expect(alert.informativeText.contains("0 notes"))
        #expect(alert.informativeText.contains("0 recent task names"))
        #expect(alert.informativeText.contains("cannot be undone"))
    }

    static func key(_ characters: String, code: UInt16, modifiers: NSEvent.ModifierFlags = [],
                    in window: NSWindow) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
                         windowNumber: window.windowNumber,
                         context: nil, characters: characters, charactersIgnoringModifiers: characters,
                         isARepeat: false, keyCode: code)!
    }

    @Test("Escape in the confirmation's window cancels it and is consumed; other keys and other windows pass through (AC-09; review 2026-12-19, finding 5, R2-2)")
    func escapeCancelsTheConfirmation() {
        let alertWindow = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 40, height: 40),
                                   styleMask: [.titled], backing: .buffered, defer: false)
        let popover = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 40, height: 40),
                               styleMask: [.titled], backing: .buffered, defer: false)
        for window in [alertWindow, popover] { window.isReleasedWhenClosed = false; window.orderBack(nil) }
        defer { alertWindow.close(); popover.close() }
        #expect(alertWindow.windowNumber > 0 && popover.windowNumber > 0, "sanity: both windows are on screen")

        var cancels = 0
        let escape = Self.key("\u{1b}", code: SystemResetAlerts.escapeKeyCode, in: alertWindow)
        #expect(SystemResetAlerts.cancelsOnEscape(escape, in: alertWindow) { cancels += 1 } == nil)
        #expect(cancels == 1)

        for passing in [Self.key("\r", code: 0x24, in: alertWindow), Self.key("r", code: 0x0F, in: alertWindow),
                        Self.key("\u{1b}", code: SystemResetAlerts.escapeKeyCode, modifiers: .command, in: alertWindow),
                        Self.key("\u{1b}", code: SystemResetAlerts.escapeKeyCode, in: popover)] {
            #expect(SystemResetAlerts.cancelsOnEscape(passing, in: alertWindow) { cancels += 1 } === passing)
        }
        #expect(SystemResetAlerts.cancelsOnEscape(escape, in: nil) { cancels += 1 } === escape,
                "no alert window, nothing to cancel")
        #expect(cancels == 1, "only a plain Escape in the confirmation's own window cancels")
    }

    // MARK: The prompt's sequence of alerts

    static func prompt(_ rig: LocalDataResetTests.Rig) -> (LocalDataResetPrompt, FakeResetAlerts) {
        let alerts = FakeResetAlerts()
        let prompt = LocalDataResetPrompt(reset: rig.reset, alerts: alerts, onResetDone: {})
        alerts.prompt = prompt
        return (prompt, alerts)
    }

    @Test("a refusal is shown without asking (AC-11, AC-14)")
    func refusalIsShownWithoutAsking() async throws {
        let rig = try await LocalDataResetTests.Rig()
        let (prompt, alerts) = Self.prompt(rig)
        rig.controller.start(focusDuration: .seconds(60), title: nil)
        await prompt.run()
        #expect(alerts.confirmations.isEmpty)
        #expect(alerts.messages.map(\.title) == [LocalDataResetPrompt.notResetTitle])
        #expect(alerts.messages.first?.message == LocalDataReset.message(for: .sessionInProgress))
    }

    @Test("cancelling the confirmation removes nothing and shows nothing more (AC-10)")
    func cancelChangesNothing() async throws {
        let rig = try await LocalDataResetTests.Rig()
        try await rig.recordOneFocus()
        let (prompt, alerts) = Self.prompt(rig)
        alerts.confirms = false
        await prompt.run()
        #expect(alerts.confirmations == [LocalDataCounts(sessions: 1, notes: 1, recentTaskNames: 1)])
        #expect(alerts.messages.isEmpty)
        #expect(try await rig.counts() == LocalDataCounts(sessions: 1, notes: 1, recentTaskNames: 1))
        #expect(await rig.resetter.removalCalls == 0)
    }

    @Test("each outcome is shown with its own message (AC-09, AC-13, AC-16)")
    func eachOutcomeShowsItsMessage() async throws {
        let done = try await LocalDataResetTests.Rig()
        let (donePrompt, doneAlerts) = Self.prompt(done)
        doneAlerts.confirms = true
        await donePrompt.run()
        #expect(doneAlerts.messages.map(\.title) == [LocalDataResetPrompt.resetTitle])
        #expect(doneAlerts.messages.first?.message == LocalDataResetPrompt.doneMessage)

        let failed = try await LocalDataResetTests.Rig()
        await failed.resetter.setFailsRemoval(true)
        let (failedPrompt, failedAlerts) = Self.prompt(failed)
        failedAlerts.confirms = true
        await failedPrompt.run()
        #expect(failedAlerts.messages.map(\.title) == [LocalDataResetPrompt.notResetTitle])
        #expect(failedAlerts.messages.first?.message == LocalDataReset.failedMessage)

        let stillOn = try await LocalDataResetTests.Rig(login: .on)
        stillOn.loginItem.refusesUnregister = true
        let (stillOnPrompt, stillOnAlerts) = Self.prompt(stillOn)
        stillOnAlerts.confirms = true
        await stillOnPrompt.run()
        #expect(stillOnAlerts.messages.map(\.title) == [LocalDataResetPrompt.resetTitle])
        #expect(stillOnAlerts.messages.first?.message == LocalDataReset.openAtLoginStillOnMessage)
        #expect(try await stillOn.counts() == LocalDataResetTests.empty)
    }

    @Test("the button is disabled while any alert is up")
    func busyWhileAlertsAreUp() async throws {
        let rig = try await LocalDataResetTests.Rig()
        let (prompt, alerts) = Self.prompt(rig)
        alerts.confirms = true
        #expect(!prompt.isBusy)
        await prompt.run()
        #expect(alerts.busyWhileShown == [true, true])
        #expect(!prompt.isBusy)

        let (view, _, _, prefs) = Self.section()
        defer { prefs.discard() }
        #expect(!view.isResetDisabled)
    }

    // MARK: Wiring (composition)

    @MainActor final class Counter { var n = 0 }

    struct Wired {
        let controller: SessionController
        let menuBar: MenuBarController
        let wiring: AppComposition.PersistenceWiring
        let login: FakeLoginItem
        let presentation: RecordingPresentation
    }

    static func wired(login state: LoginItemState = .off) async throws -> Wired {
        let container = try makeWorklogTestContainer()
        let (controller, menuBar) = AppComposition.makeMenuBar(clock: TestClock())
        let login = FakeLoginItem(reporting: state)
        let presentation = RecordingPresentation()
        let wiring = await AppComposition.wirePersistenceForTesting(
            controller: controller, menuBar: menuBar,
            store: SessionStore(container: container), settingsStore: SettingsStore(container: container),
            enrichmentStore: SessionEnrichmentStore(container: container), storeIsDurable: true,
            notificationCenter: NotificationCenter(),
            notePromptBoundaryStore: FakeNotePromptBoundaryStoring(),
            appChrome: .forTesting(loginItem: login, presentation: presentation)
        )
        await wiring.restored.value
        return Wired(controller: controller, menuBar: menuBar, wiring: wiring, login: login, presentation: presentation)
    }

    @Test("a format chosen in the section reaches the status item (AC-07)")
    func formatChangeReachesTheMenuBar() async throws {
        let app = try await Self.wired()
        #expect(app.menuBar.titleFormat == .default)
        app.wiring.appChromeModel.setFormat(.iconOnly)
        #expect(app.menuBar.titleFormat == .iconOnly)
    }

    @Test("showing the settings window reads open at login from macOS first (AC-04)")
    func showingTheWindowRereadsOpenAtLogin() async throws {
        let app = try await Self.wired(login: .off)
        defer { app.wiring.settingsWindowController.window?.close() }
        app.login.reportedState = .on                  // changed in System Settings meanwhile
        app.wiring.settingsWindowController.activateApp = {}
        app.wiring.settingsWindowController.show()
        #expect(app.wiring.appChromeModel.loginItemState == .on)

        app.login.reportedState = .approvalNeeded
        app.wiring.settingsWindowController.show()     // brought forward again
        #expect(app.wiring.appChromeModel.loginItemState == .approvalNeeded)
    }

    @Test("a Dock change brings the open settings window back to the front without resyncing it (AC-05)")
    func dockChangeBringsTheWindowForward() async throws {
        let app = try await Self.wired()
        let window = app.wiring.settingsWindowController
        defer { window.window?.close() }
        let activations = Counter()
        window.activateApp = { activations.n += 1 }
        window.show()
        let resyncs = Counter()
        window.resyncContent = { resyncs.n += 1 }
        let afterShow = activations.n

        app.wiring.appChromeModel.setDockIconVisible(true)
        #expect(app.presentation.applied.last == .regular)
        #expect(await eventually { activations.n == afterShow + 1 })
        #expect(resyncs.n == 0, "an edit in progress is not replaced")
    }

    @Test("a notification response marks the activation it causes as FocusBar's own (T5 note)")
    func notificationResponseMarksOwnActivation() async throws {
        let (_, menuBar) = AppComposition.makeMenuBar(clock: TestClock())
        let notifier = NotificationManager(center: FakeUserNotificationCentering())
        AppComposition.markNotificationResponsesAsOwnActivations(notifier: notifier, menuBar: menuBar)
        #expect(!menuBar.hasOwnClickMark)

        notifier.receiveTappedAction(notificationID: "stale", actionIdentifier: "none", completion: {})
        #expect(await eventually { menuBar.hasOwnClickMark })

        let shown = AppComposition.handleActivation(
            .becameActive, presentation: .regular, menuBar: menuBar, hasVisibleWindow: false,
            isLaunchActivation: false, showSettings: {}, bringWelcomeForward: nil)
        #expect(!shown, "the activation a notification click caused does not open the settings window")
    }
}
