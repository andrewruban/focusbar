import Testing
import AppKit
import FocusCore
@testable import FocusBar

/// first-run-onboarding T8 (ADR-0001, ADR-0004; spec AC-02, AC-03, AC-05, AC-06, AC-07, AC-08,
/// AC-10, AC-13): the activation rule's welcome target, and the presenter that decides when the
/// welcome shows, writes its record on every ending, and opens the settings window when a choice did
/// not take effect.
@MainActor
@Suite("WelcomePresenter and the activation target (first-run-onboarding T8)", .serialized)
struct WelcomePresenterTests {

    // MARK: Doubles

    /// A welcome window that records what it was asked to do, so no test orders a window front.
    @MainActor
    final class RecordingWelcomeWindow: WelcomeWindowing {
        let model: WelcomeModel
        private(set) var shows = 0
        private(set) var bringsToFront = 0
        private(set) var closes = 0
        private(set) var isOpen = false

        init(model: WelcomeModel) { self.model = model }
        func show() { shows += 1; isOpen = true }
        func bringToFront() { if isOpen { bringsToFront += 1 } }
        func close() { closes += 1; isOpen = false }
    }

    @MainActor
    final class Rig {
        let welcome: WelcomeRig
        var storeIsDurable = true
        /// What the store read answers; `nil` throws.
        var holdsRecord: Bool? = false
        private(set) var recordReads = 0
        private(set) var windows: [RecordingWelcomeWindow] = []
        private(set) var settingsShows = 0
        private(set) var loginMessages: [String] = []
        private(set) var presenter: WelcomePresenter!

        init(login: LoginItemState = .off, preferences: InMemoryAppChromePreferences? = nil) async {
            welcome = await WelcomeRig(login: login)
            makePresenter()
        }

        /// A new presenter over the same preferences and owners — the next launch's.
        func makePresenter() {
            presenter = WelcomePresenter(dependencies: .init(
                preferences: welcome.preferences,
                storeIsDurable: { [unowned self] in storeIsDurable },
                holdsAnyRecord: { [unowned self] in
                    recordReads += 1
                    guard let holdsRecord else { throw StoredDataNotReachable() }
                    return holdsRecord
                },
                session: welcome.session,
                makeModel: { [unowned self] in WelcomeModel(owners: welcome.owners) },
                makeWindow: { [unowned self] model in
                    let window = RecordingWelcomeWindow(model: model)
                    windows.append(window)
                    return window
                },
                showSettings: { [unowned self] in settingsShows += 1 },
                presentLoginMessage: { [unowned self] in loginMessages.append($0) }
            ))
        }

        var window: RecordingWelcomeWindow? { windows.last }
        var model: WelcomeModel? { windows.last?.model }
    }

    // MARK: The activation target (AC-08)

    static func facts(presentation: AppPresentation = .regular, visible: Bool = true, finished: Bool = true,
                      ownClick: Bool = false, launch: Bool = false, welcome: Bool) -> ActivationFacts {
        ActivationFacts(presentation: presentation, hasVisibleWindow: visible, launchFinished: finished,
                        activationFromMenuBarClick: ownClick, isLaunchActivation: launch, welcomeIsOpen: welcome)
    }

    @Test("while the welcome is open, a reopen targets it in both presentations, also with the settings window open")
    func reopenTargetsTheWelcome() {
        for presentation in [AppPresentation.agent, .regular] {
            #expect(ActivationResponse.target(for: .reopen, Self.facts(presentation: presentation, welcome: true)) == .welcome)
        }
    }

    @Test("while the welcome is open, a switch-in with the Dock icon targets it even though a window is visible")
    func switchInTargetsTheWelcome() {
        #expect(ActivationResponse.target(for: .becameActive, Self.facts(visible: true, welcome: true)) == .welcome)
    }

    @Test("the own menu-bar click, the launch's own activation, an agent activation and an unfinished launch target nothing")
    func whatTargetsNothing() {
        #expect(ActivationResponse.target(for: .becameActive, Self.facts(ownClick: true, welcome: true)) == .none)
        #expect(ActivationResponse.target(for: .becameActive, Self.facts(launch: true, welcome: true)) == .none)
        #expect(ActivationResponse.target(for: .becameActive, Self.facts(presentation: .agent, welcome: true)) == .none)
        #expect(ActivationResponse.target(for: .reopen, Self.facts(finished: false, welcome: true)) == .none)
    }

    @Test("with the welcome closed the target is the settings window exactly when the existing rule says so")
    func closedWelcomeKeepsTheSettingsRule() {
        for facts in ActivationResponseTests.everyFacts {
            for event in [ActivationEvent.reopen, .becameActive] {
                let expected: ActivationTarget = ActivationResponse.showsSettingsWindow(for: event, facts) ? .settings : .none
                #expect(ActivationResponse.target(for: event, facts) == expected, "\(event) \(facts)")
            }
        }
    }

    @Test("handleActivation brings the welcome forward instead of the settings window while it is open")
    func handleActivationRoutesToTheWelcome() {
        var settings = 0
        var welcome = 0
        let shown = AppComposition.handleActivation(
            .reopen, presentation: .agent, menuBar: nil, hasVisibleWindow: true, isLaunchActivation: false,
            showSettings: { settings += 1 }, bringWelcomeForward: { welcome += 1 })
        #expect(shown && welcome == 1 && settings == 0)

        let closed = AppComposition.handleActivation(
            .reopen, presentation: .agent, menuBar: nil, hasVisibleWindow: false, isLaunchActivation: false,
            showSettings: { settings += 1 }, bringWelcomeForward: nil)
        #expect(closed && settings == 1 && welcome == 1)
    }

    // MARK: When it shows (AC-06, AC-13)

    @Test("a first launch shows the welcome once and reads the notifications row")
    func firstLaunchShows() async {
        let rig = await Rig()
        #expect(await rig.presenter.offerAtLaunch())
        #expect(rig.windows.count == 1 && rig.window?.shows == 1)
        #expect(rig.presenter.isOpen)
        #expect(await eventually { rig.model?.notificationState == .notAsked })
    }

    @Test("open at login off, on or waiting for approval decides nothing", arguments: [
        LoginItemState.off, .on, .approvalNeeded,
    ])
    func loginDecidesNothing(_ state: LoginItemState) async {
        let rig = await Rig(login: state)
        #expect(await rig.presenter.offerAtLaunch())
    }

    @Test("a stored record of any kind keeps it shut: an upgrader with local data sees no welcome and nothing changes")
    func recordKeepsItShut() async {
        let rig = await Rig()
        rig.holdsRecord = true
        let before = await rig.welcome.writes()
        #expect(await rig.presenter.offerAtLaunch() == false)
        #expect(rig.windows.isEmpty)
        #expect(await rig.welcome.writes() == before, "the rhythm, the Dock icon and open at login as they were")
        #expect(rig.welcome.preferences.welcomeFinished == false)
    }

    @Test("an Engineer preference, the welcome record or a restored session keeps it shut")
    func otherTracesKeepItShut() async {
        let preference = await Rig()
        preference.welcome.preferences.showsDockIcon = false   // saved at its default
        #expect(await preference.presenter.offerAtLaunch() == false)

        let finished = await Rig()
        finished.welcome.preferences.welcomeFinished = true
        #expect(await finished.presenter.offerAtLaunch() == false)

        let restored = await Rig()
        restored.welcome.session.start(focusDuration: .seconds(1500), title: nil)
        #expect(await restored.presenter.offerAtLaunch() == false)

        #expect(preference.windows.isEmpty && finished.windows.isEmpty && restored.windows.isEmpty)
    }

    @Test("an unreachable store shows nothing and records nothing, and is not read")
    func unreachableStore() async {
        let rig = await Rig()
        rig.storeIsDurable = false
        #expect(await rig.presenter.offerAtLaunch() == false)
        #expect(rig.recordReads == 0)
        #expect(rig.welcome.preferences.welcomeFinished == false)

        let throwing = await Rig()
        throwing.holdsRecord = nil
        #expect(await throwing.presenter.offerAtLaunch() == false, "a read that throws counts as not reachable")
        #expect(throwing.welcome.preferences.welcomeFinished == false)
    }

    // MARK: Endings (AC-02, AC-03, AC-05, AC-07)

    @Test("Start and Skip both record the welcome finished and close the window")
    func everyEndingRecords() async {
        let started = await Rig()
        await started.presenter.offerAtLaunch()
        await started.model?.start()
        #expect(started.welcome.preferences.welcomeFinished)
        #expect(started.window?.closes == 1 && !started.presenter.isOpen)

        let skipped = await Rig()
        await skipped.presenter.offerAtLaunch()
        skipped.model?.skip()
        #expect(skipped.welcome.preferences.welcomeFinished)
        #expect(skipped.window?.closes == 1)
    }

    @Test("a Start where everything took effect opens nothing else")
    func successfulStartOpensNothing() async {
        let rig = await Rig()
        await rig.presenter.offerAtLaunch()
        rig.model?.choices.showsDockIcon = true
        await rig.model?.start()
        #expect(rig.settingsShows == 0)
    }

    @Test("open at login refused opens the settings window and puts the message back once it is open")
    func refusedLoginOpensSettings() async {
        let rig = await Rig(login: .off)
        rig.welcome.login.refusesRegister = true
        await rig.presenter.offerAtLaunch()
        rig.model?.choices.opensAtLogin = true
        await rig.model?.start()
        #expect(rig.settingsShows == 1)
        #expect(rig.loginMessages == [AppChromeSettingsModel.registerRefusedMessage])
        #expect(rig.welcome.preferences.welcomeFinished)
    }

    @Test("approval needed opens the settings window with no refusal message")
    func approvalOpensSettings() async {
        let rig = await Rig(login: .off)
        rig.welcome.login.stateAfterRegister = .approvalNeeded
        await rig.presenter.offerAtLaunch()
        rig.model?.choices.opensAtLogin = true
        await rig.model?.start()
        #expect(rig.settingsShows == 1 && rig.loginMessages.isEmpty)
    }

    @Test("a rhythm not saved keeps the record and opens the settings window")
    func rhythmNotSavedOpensSettings() async {
        let rig = await Rig()
        await (rig.welcome.settingsStore as! SpySettingsStoring).setShouldThrowOnWrite(true)
        await rig.presenter.offerAtLaunch()
        rig.model?.choices.preset = .classic
        await rig.model?.start()
        #expect(rig.welcome.preferences.welcomeFinished, "the record does not depend on the stored data")
        #expect(rig.settingsShows == 1)
    }

    // MARK: Quitting with it open (AC-06)

    @Test("a quit with the welcome open records nothing; the next launch shows it again while still a first launch")
    func quitWithItOpen() async {
        let rig = await Rig()
        await rig.presenter.offerAtLaunch()
        rig.makePresenter()                                  // quit, launch again
        #expect(rig.welcome.preferences.welcomeFinished == false)
        #expect(await rig.presenter.offerAtLaunch())
        #expect(rig.windows.count == 2)

        let changed = await Rig()
        await changed.presenter.offerAtLaunch()
        changed.welcome.appChrome.setDockIconVisible(true)  // the settings window, while it was open
        changed.makePresenter()
        #expect(await changed.presenter.offerAtLaunch() == false, "something was changed: not a first launch")
    }

    // MARK: After a reset (AC-10)

    @Test("after a reset the welcome shows a fresh snapshot of what is now in effect")
    func showsAfterReset() async {
        let rig = await Rig()
        rig.welcome.preferences.welcomeFinished = true
        rig.welcome.appChrome.setDockIconVisible(true)
        // The reset: preferences cleared, the App section re-read.
        rig.welcome.preferences.clearFocusBarPreferences()
        rig.welcome.appChrome.resetToFirstLaunch()
        rig.presenter.showAfterReset()
        #expect(rig.window?.shows == 1)
        #expect(rig.model?.opening.showsDockIcon == false, "the defaults now in effect")
    }

    @Test("a reset while the welcome is open replaces it with a fresh one, recording nothing")
    func resetWhileOpen() async {
        let rig = await Rig()
        await rig.presenter.offerAtLaunch()
        let first = rig.window
        rig.presenter.showAfterReset()
        #expect(first?.closes == 1)
        #expect(rig.windows.count == 2 && rig.window?.shows == 1)
        #expect(rig.welcome.preferences.welcomeFinished == false)
    }

    @Test("bringToFront reaches the open welcome only")
    func bringToFront() async {
        let rig = await Rig()
        rig.presenter.bringToFront()
        await rig.presenter.offerAtLaunch()
        rig.presenter.bringToFront()
        #expect(rig.window?.bringsToFront == 1)
    }
}
