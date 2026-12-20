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

        /// `storedFocusRemaining`: the store holds a running focus with that much left, captured
        /// at the rig clock's start, which the launch restore brings back.
        init(loadDelay: Duration = .zero, wakeSettleTimeout: Duration = GlobalShortcutController.wakeSettleTimeout,
             storedFocusRemaining: Duration? = nil) async {
            session = SessionController(clock: clock, tickInterval: .seconds(3600))
            session.applyCommittedSettings(.mvpDefaults(focusDuration: .seconds(1500)), isLaunchSeed: true)
            store = DelayedSessionStoring(loadDelay: loadDelay)
            if let storedFocusRemaining {
                await store.setStubbedSnapshot(makeSnapshot(state: .focus(remaining: storedFocusRemaining), capturedAt: clock.now))
            }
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
        rig.clock.advance(by: .seconds(600))
        let t0 = ContinuousClock.now
        await rig.press(.finish, at: t0)
        #expect(rig.presenter.shown.last == "Press again to end the focus early")
        await rig.press(.finish, at: t0.advanced(by: .milliseconds(800)))
        guard case .awaitingNext = rig.session.state else {
            Issue.record("expected the focus ended, got \(rig.session.state)")
            return
        }
        #expect(rig.presenter.shown.last == "Focus ended early")
        // As the popover's End early: the partial focus is recorded (test plan AC-02, review F8).
        let recorded = await eventually { await rig.store.recordedSessions.count == 1 }
        #expect(recorded, "the partial focus is recorded")
        if recorded {
            let session = await rig.store.recordedSessions[0]
            #expect(session.planned == .seconds(1500))
            #expect(session.actual == .seconds(600))
            #expect(session.overtime == .zero)
        }

        // A fresh focus: a single press lapses after the window and its text goes.
        await rig.press(.startPause)
        await rig.press(.finish)
        #expect(rig.presenter.isShowing)
        rig.scheduler.advance(by: .milliseconds(2100))
        #expect(!rig.presenter.isShowing, "the press-again text is gone at the 2 s lapse")
    }

    @Test("two finish presses in overtime finish the focus and record its overtime")
    func overtimeFinish() async throws {
        // A 10 s focus caught up 70 s later: 60 s into overtime (test plan AC-02, review F8).
        let rig = await Rig(storedFocusRemaining: .seconds(10))
        rig.sut.setEnabled(true)
        rig.clock.advance(by: .seconds(70))
        await rig.coordinator.realignAfterWake()
        guard case .overtime = rig.session.state else {
            Issue.record("expected overtime, got \(rig.session.state)")
            return
        }
        let t0 = ContinuousClock.now
        await rig.press(.finish, at: t0)
        #expect(rig.presenter.shown.last == "Press again to finish the focus")
        await rig.press(.finish, at: t0.advanced(by: .milliseconds(500)))
        guard case .awaitingNext = rig.session.state else {
            Issue.record("expected the focus finished, got \(rig.session.state)")
            return
        }
        #expect(rig.presenter.shown.last == "Focus finished")
        try #require(await eventually { await rig.store.recordedSessions.count == 1 }, "the focus is recorded")
        let session = await rig.store.recordedSessions[0]
        #expect(session.overtime == .seconds(60))
        #expect(session.actual == session.planned + session.overtime)
    }

    @Test("a second press that went down inside the window finishes even when handled after it")
    func queuedInWindowPressFinishes() async {
        let rig = await Rig()
        rig.sut.setEnabled(true)
        await rig.press(.startPause)
        let t0 = ContinuousClock.now
        await rig.press(.finish, at: t0)
        // The key goes down at 1.9 s, but the window's lapse fires before the queued press is
        // handled (review F5): the key-down time decides, not the lapse timer.
        rig.registrar.emit(.down(.finish, at: t0.advanced(by: .milliseconds(1900))))
        rig.registrar.emit(.up(.finish))
        rig.scheduler.advance(by: .milliseconds(2100))
        await rig.sut.awaitPressesHandled()
        guard case .awaitingNext = rig.session.state else {
            Issue.record("expected the focus ended, got \(rig.session.state)")
            return
        }
        #expect(rig.presenter.shown.last == "Focus ended early")
    }

    @Test("a lapse deferred for a queued press still lapses the request if that press does not finish")
    func deferredLapseStillLapses() async throws {
        let rig = await Rig(loadDelay: .milliseconds(600), wakeSettleTimeout: .milliseconds(50))
        rig.sut.setEnabled(true)
        await rig.press(.startPause)
        let t0 = ContinuousClock.now
        await rig.press(.finish, at: t0)
        let waking = Task { @MainActor in await rig.coordinator.realignAfterWake() }
        try #require(await rig.store.waitUntilLoadBegins(atLeast: 2))
        // The queued press is refused (still catching up), so the request it held open lapses.
        rig.registrar.emit(.down(.finish, at: t0.advanced(by: .milliseconds(1900))))
        rig.registrar.emit(.up(.finish))
        rig.scheduler.advance(by: .milliseconds(2100))
        await rig.sut.awaitPressesHandled()
        #expect(rig.presenter.shown.last == ShortcutConfirmationText.catchingUpAfterSleep)
        // Checked while the realignment is still loading (600 ms against the 50 ms bound), so it
        // is the deferred lapse that ended the request, not the realignment's own reconcile.
        #expect(!rig.sut.isFinishPending, "the lapse deferred for the refused press is applied after it")
        await waking.value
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

    @Test("a press waits for a pending wake realignment and acts on the caught-up state")
    func waitsForTheWake() async throws {
        // A 10 s focus, then 300 s asleep: until the realignment lands the timer still says
        // `.focus`, where start/pause would pause it; caught up, it is overtime, where start/pause
        // is refused (review F7 — the press must act on the state after the realignment).
        let rig = await Rig(loadDelay: .milliseconds(150), storedFocusRemaining: .seconds(10))
        try #require(rig.session.state == .focus(remaining: .seconds(10)))
        rig.sut.setEnabled(true)
        rig.clock.advance(by: .seconds(300))
        let waking = Task { @MainActor in await rig.coordinator.realignAfterWake() }
        try #require(await rig.store.waitUntilLoadBegins(atLeast: 2))
        await rig.press(.startPause)
        guard case .overtime = rig.session.state else {
            Issue.record("expected the caught-up overtime, got \(rig.session.state)")
            return
        }
        #expect(rig.presenter.shown.last == ShortcutConfirmationText.refused(.overtimeEndsWithFinishOrConvert))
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

    @Test("a press queued behind a wake does nothing once the switch goes off or the quit starts",
          arguments: [false, true])
    func queuedPressAfterOffDoesNothing(quitting: Bool) async throws {
        // Review round 2, N1: `receive` checks the switch, but a press already queued behind a
        // realignment used to act up to 2 s later regardless (AC-06, AC-09).
        let rig = await Rig(loadDelay: .milliseconds(300))
        rig.sut.setEnabled(true)
        let waking = Task { @MainActor in await rig.coordinator.realignAfterWake() }
        try #require(await rig.store.waitUntilLoadBegins(atLeast: 2))
        rig.registrar.emit(.down(.startPause, at: .now))
        rig.registrar.emit(.up(.startPause))
        if quitting { rig.sut.releaseAll() } else { rig.sut.setEnabled(false) }
        await rig.sut.awaitPressesHandled()
        await waking.value
        #expect(rig.session.state == .idle, "the queued press must not start a focus")
        #expect(rig.presenter.shown.isEmpty, "nor confirm anything")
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
