import Testing
import Foundation
import FocusCore
@testable import FocusBar

/// T9 — global-hotkeys SAD §5/§6, ADR-0002, ADR-0004: the controller that owns the registrar, the
/// press filter and interpreter, the press queue and the shortcuts' availability.
@MainActor
@Suite("Global shortcut controller", .timeLimit(.minutes(1)))
struct GlobalShortcutControllerTests {

    @MainActor
    struct Rig {
        let clock = TestClock()
        let session: SessionController
        let coordinator: SessionPersistenceCoordinator
        let store: DelayedSessionStoring
        let registrar = RecordingShortcutRegistrar()
        let presenter = RecordingConfirmationPresenter()
        let scheduler = ManualDelayScheduler()
        let sides: PopoverSideModel
        let sut: GlobalShortcutController

        init(loadDelay: Duration = .zero, wakeSettleTimeout: Duration = GlobalShortcutController.wakeSettleTimeout) async {
            session = SessionController(clock: clock, tickInterval: .seconds(3600))
            session.applyCommittedSettings(.mvpDefaults(focusDuration: .seconds(1500)), isLaunchSeed: true)
            store = DelayedSessionStoring(loadDelay: loadDelay)
            coordinator = SessionPersistenceCoordinator(store: store)
            coordinator.attach(to: session)
            await coordinator.restore()
            sides = PopoverSideModel(today: AppComposition.makeTodayModelForTesting(coordinator: coordinator))
            sut = GlobalShortcutController(
                session: session, persistence: coordinator, registrar: registrar, sides: sides,
                confirmation: ShortcutConfirmation(presenter: presenter, scheduler: scheduler),
                scheduler: scheduler, wakeSettleTimeout: wakeSettleTimeout
            )
        }

        func press(_ shortcut: GlobalShortcut, at instant: ContinuousClock.Instant = .now) async {
            registrar.emit(.down(shortcut, at: instant))
            registrar.emit(.up(shortcut))
            await sut.awaitPressesHandled()
        }
    }

    @Test("each press reaches SessionController with the shortcut origin and is confirmed")
    func pressesCarryTheShortcutOrigin() async {
        let rig = await Rig()
        var origins: [SessionController.StateChangeOrigin] = []
        // Wraps the coordinator's own hook, which fans out to `addObserver` observers only after
        // each write lands — asynchronously.
        let coordinatorHook = rig.session.onStateChange
        rig.session.onStateChange = { state, session, origin in
            origins.append(origin)
            coordinatorHook?(state, session, origin)
        }
        rig.sut.setEnabled(true)

        await rig.press(.startPause)
        #expect(rig.session.state == .focus(remaining: .seconds(1500)))
        await rig.press(.startPause)
        guard case .paused = rig.session.state else {
            Issue.record("expected paused, got \(rig.session.state)")
            return
        }
        #expect(origins == [.shortcut, .shortcut])
        #expect(rig.presenter.shown == ["Focus started · 25:00", "Focus paused · 25:00"])
    }

    @Test("a held key acts once; the next press needs the key to go down again")
    func repeatsAreDropped() async {
        let rig = await Rig()
        rig.sut.setEnabled(true)
        let now = ContinuousClock.now
        rig.registrar.emit(.down(.startPause, at: now))
        rig.registrar.emit(.down(.startPause, at: now.advanced(by: .milliseconds(30))))
        rig.registrar.emit(.down(.startPause, at: now.advanced(by: .milliseconds(60))))
        await rig.sut.awaitPressesHandled()
        #expect(rig.session.state == .focus(remaining: .seconds(1500)))
        #expect(rig.presenter.shown.count == 1, "a repeat shows nothing")
    }

    @Test("a start uses the typed task name and empties the form; a refused start keeps it")
    func draftIsReadAndDiscardedOnlyAfterAStart() async {
        let rig = await Rig()
        rig.sut.setEnabled(true)
        let draft = rig.sides.timerDraft { FocusPickerModel(onStart: { _, _ in }) }
        draft.title = "  Write the report "

        let token = rig.session.takeStartLatch()
        await rig.press(.startPause)
        #expect(rig.session.state == .idle)
        #expect(rig.presenter.shown.last == "Starting waits for the reset to finish")
        #expect(rig.sides.draftTitle == "Write the report", "a refused start keeps the draft")
        if let token { rig.session.releaseStartLatch(token) }

        await rig.press(.startPause)
        #expect(rig.session.snapshot().title == "Write the report")
        #expect(rig.sides.draftTitle == nil, "the form is emptied after a start, as after its button")
        #expect(!rig.presenter.shown.last!.contains("Write the report"), "the task name never shows")
    }

    @Test("two finish presses end the focus; the press-again text is dismissed at the lapse")
    func finishFlow() async {
        let rig = await Rig()
        rig.sut.setEnabled(true)
        await rig.press(.startPause)
        let t0 = ContinuousClock.now
        await rig.press(.finish, at: t0)
        #expect(rig.presenter.shown.last == "Press again to end the focus early")
        await rig.press(.finish, at: t0.advanced(by: .milliseconds(800)))
        guard case .awaitingNext = rig.session.state else {
            Issue.record("expected the focus ended, got \(rig.session.state)")
            return
        }
        #expect(rig.presenter.shown.last == "Focus ended early")

        // A fresh focus: a single press lapses after the window and its text goes.
        await rig.press(.startPause)
        await rig.press(.finish)
        #expect(rig.presenter.isShowing)
        rig.scheduler.advance(by: .milliseconds(2100))
        #expect(!rig.presenter.isShowing, "the press-again text is gone at the 2 s lapse")
    }

    @Test("a pause from the popover between the presses dismisses the press-again text at once")
    func pauseObservedDismisses() async throws {
        let rig = await Rig()
        rig.sut.setEnabled(true)
        await rig.press(.startPause)
        await rig.press(.finish)
        #expect(rig.presenter.isShowing)
        rig.session.pause()
        try await Task.sleep(for: .milliseconds(20))   // observation fires on the next turn
        #expect(!rig.presenter.isShowing)
    }

    @Test("a press waits for a pending wake realignment and then applies")
    func waitsForTheWake() async throws {
        let rig = await Rig(loadDelay: .milliseconds(150))
        rig.sut.setEnabled(true)
        let waking = Task { @MainActor in await rig.coordinator.realignAfterWake() }
        try #require(await rig.store.waitUntilLoadBegins(atLeast: 2))
        await rig.press(.startPause)
        #expect(rig.session.state == .focus(remaining: .seconds(1500)))
        await waking.value
    }

    @Test("a press still waiting after the bound is refused with the catching-up text")
    func wakeTimeoutRefuses() async throws {
        let rig = await Rig(loadDelay: .milliseconds(600), wakeSettleTimeout: .milliseconds(50))
        rig.sut.setEnabled(true)
        let waking = Task { @MainActor in await rig.coordinator.realignAfterWake() }
        try #require(await rig.store.waitUntilLoadBegins(atLeast: 2))
        await rig.press(.startPause)
        #expect(rig.session.state == .idle)
        #expect(rig.presenter.shown.last == ShortcutConfirmationText.catchingUpAfterSleep)
        await waking.value
    }

    @Test("turning on claims both; off releases both; availability never names an unheld combination")
    func enableAndAvailability() async {
        let rig = await Rig()
        rig.registrar.outcomes[.finish] = .refusedBySystem
        rig.sut.setEnabled(true)
        #expect(rig.registrar.held == [.startPause])
        #expect(rig.sut.availability(of: .startPause) == .available)
        #expect(rig.sut.availability(of: .finish) == .refusedBySystem)
        for shortcut in GlobalShortcut.allCases {
            #expect((rig.sut.availability(of: shortcut) == .available) == rig.registrar.held.contains(shortcut))
        }

        rig.sut.setEnabled(false)
        #expect(rig.registrar.held.isEmpty)
        #expect(GlobalShortcut.allCases.allSatisfy { rig.sut.availability(of: $0) == nil })

        rig.registrar.outcomes[.finish] = nil
        rig.sut.setEnabled(true)
        #expect(rig.registrar.held == [.startPause, .finish], "turning on tries again")
        rig.sut.releaseAll()
        #expect(rig.registrar.held.isEmpty, "quit leaves nothing held")
    }

    @Test("presses delivered while off are ignored")
    func offIgnoresPresses() async {
        let rig = await Rig()
        rig.sut.setEnabled(true)
        rig.sut.setEnabled(false)
        await rig.press(.startPause)
        #expect(rig.session.state == .idle)
        #expect(rig.presenter.shown.isEmpty)
    }

    @Test("a start in a launch without the history carries the notice and stays 4 s")
    func historyNotice() async {
        let rig = await Rig()
        rig.coordinator.markStoreNotDurable()
        rig.sut.setEnabled(true)
        await rig.press(.startPause)
        #expect(rig.presenter.shown.last == ShortcutConfirmationText.withHistoryNotice("Focus started · 25:00"))
        rig.scheduler.advance(by: .milliseconds(3999))
        #expect(rig.presenter.isShowing)
        rig.scheduler.advance(by: .milliseconds(1))
        #expect(!rig.presenter.isShowing)
    }

    @Test("turning the shortcuts off lapses a pending finish and dismisses its text")
    func offLapsesThePendingFinish() async {
        let rig = await Rig()
        rig.sut.setEnabled(true)
        await rig.press(.startPause)
        await rig.press(.finish)
        #expect(rig.presenter.isShowing)
        rig.sut.setEnabled(false)
        #expect(!rig.presenter.isShowing)
        rig.sut.setEnabled(true)
        await rig.press(.finish)
        #expect(rig.presenter.shown.last == "Press again to end the focus early", "the old request did not survive")
    }
}
