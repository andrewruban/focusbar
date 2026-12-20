import Testing
import AppKit
import FocusCore
@testable import FocusBar

/// T7 — global-hotkeys AC-03 / AC-14: one confirmation at a time, 2 s (4 s with the history notice),
/// replaced at once by a newer one, the "press again" text up exactly as long as its request; every
/// shown text announced; the panel never takes focus or clicks.
@MainActor
@Suite("Shortcut confirmation (AC-03, AC-14)")
struct ShortcutConfirmationTests {

    private func makeSUT() -> (ShortcutConfirmation, RecordingConfirmationPresenter, ManualDelayScheduler) {
        let presenter = RecordingConfirmationPresenter()
        let scheduler = ManualDelayScheduler()
        return (ShortcutConfirmation(presenter: presenter, scheduler: scheduler), presenter, scheduler)
    }

    @Test("a confirmation is announced when shown and dismissed 2 s later")
    func twoSecondLifetime() {
        let (sut, presenter, scheduler) = makeSUT()
        sut.show("Focus paused · 12:34")
        #expect(presenter.shown == ["Focus paused · 12:34"])
        scheduler.advance(by: .milliseconds(1999))
        #expect(presenter.isShowing)
        scheduler.advance(by: .milliseconds(1))
        #expect(!presenter.isShowing)
    }

    @Test("one carrying the history notice stays 4 s")
    func fourSecondLifetimeWithNotice() {
        let (sut, presenter, scheduler) = makeSUT()
        sut.show("Focus started · 25:00", carriesHistoryNotice: true)
        scheduler.advance(by: .milliseconds(3999))
        #expect(presenter.isShowing)
        scheduler.advance(by: .milliseconds(1))
        #expect(!presenter.isShowing)
    }

    @Test("a newer confirmation replaces the current one and starts its own lifetime")
    func replacementRestartsTheLifetime() {
        let (sut, presenter, scheduler) = makeSUT()
        sut.show("first")
        scheduler.advance(by: .milliseconds(1500))
        sut.show("second")
        scheduler.advance(by: .milliseconds(1500))
        #expect(presenter.isShowing, "the first one's timer must not dismiss the second")
        #expect(presenter.shown == ["first", "second"])
        scheduler.advance(by: .milliseconds(500))
        #expect(!presenter.isShowing)
    }

    @Test("the press-again text stays until its request lapses, and only its lapse dismisses it")
    func pressAgainUntilLapse() {
        let (sut, presenter, scheduler) = makeSUT()
        sut.showPressAgain("Press again to end the focus early")
        scheduler.advance(by: .seconds(10))
        #expect(presenter.isShowing, "no timer of its own — the request's lapse ends it")
        sut.requestLapsed()
        #expect(!presenter.isShowing)

        sut.show("Focus paused · 12:34")
        sut.requestLapsed()
        #expect(presenter.isShowing, "a lapse never dismisses a confirmation that replaced the press-again text")
    }

    @Test("texts name the new state and its time, never a task name")
    func texts() {
        typealias T = ShortcutConfirmationText
        #expect(T.performed(.pause, newState: .paused(Paused(segment: .focus, remaining: .seconds(754)))) == "Focus paused · 12:34")
        #expect(T.performed(.pause, newState: .paused(Paused(segment: .shortBreak, remaining: .seconds(190)))) == "Break paused · 03:10")
        #expect(T.performed(.resume, newState: .focus(remaining: .seconds(754))) == "Focus resumed · 12:34")
        #expect(T.performed(.startStoredLength, newState: .focus(remaining: .seconds(1500))) == "Focus started · 25:00")
        #expect(T.performed(.startNext, newState: .breakRunning(.longBreak, remaining: .seconds(900))) == "Break started · 15:00")
        #expect(T.performed(.endEarly, newState: .awaitingNext(next: .shortBreak)) == "Focus ended early")
        #expect(T.performed(.finishOvertime, newState: .awaitingNext(next: .shortBreak)) == "Focus finished")
        #expect(T.pressAgain(.endEarly) == "Press again to end the focus early")
        #expect(T.pressAgain(.finishOvertime) == "Press again to finish the focus")
        #expect(T.refused(.overtimeEndsWithFinishOrConvert) == "Overtime ends with Finish or Convert to Break")
        #expect(T.refused(.noFocusToFinish) == "No focus to finish")
        #expect(T.refused(.resumeBeforeFinishing) == "Resume the focus before finishing it")
        #expect(T.refused(.breakIsNotFinished) == "A break is paused or stopped, not finished")
        #expect(T.refused(.startWaitsForReset) == "Starting waits for the reset to finish")
        #expect(T.withHistoryNotice("Focus started · 25:00")
                == "Focus started · 25:00\n" + NoticeBannerView.text(for: .historyUnavailable))
    }

    @Test("the panel never activates the app, never becomes key or main, ignores the mouse, joins every Space")
    func panelIsInert() {
        let panel = ShortcutConfirmationPanel()
        let window = panel.window
        #expect(window.styleMask.contains(.nonactivatingPanel))
        #expect(window.styleMask.contains(.borderless) || !window.styleMask.contains(.titled))
        #expect(!window.canBecomeKey)
        #expect(!window.canBecomeMain)
        #expect(window.ignoresMouseEvents)
        #expect(window.collectionBehavior.contains(.canJoinAllSpaces))
        #expect(window.collectionBehavior.contains(.fullScreenAuxiliary))
        #expect(!window.hidesOnDeactivate, "it shows while another app is active")
    }

    @Test("the panel sits centred low on the screen it is shown on")
    func panelPlacement() {
        let screen = NSRect(x: 1000, y: 0, width: 1600, height: 1000)
        let frame = ShortcutConfirmationPanel.frame(for: NSSize(width: 300, height: 60), in: screen)
        #expect(frame.midX == screen.midX)
        #expect(frame.minY > screen.minY && frame.maxY < screen.midY)
    }
}
