import Testing
import Foundation
import FocusCore
@testable import FocusBar

/// T4 — global-hotkeys ADR-0002: the pure press interpreter. AC-01 (what start/pause does per
/// state), AC-02 (finish by two presses), AC-04 (refusals, never more than the popover offers),
/// AC-05 (every lapse rule), AC-10 (the reset latch), AC-14 (the history notice flag).
@Suite("Shortcut press interpreter")
struct ShortcutPressInterpreterTests {

    private static let t0 = ContinuousClock.now
    private static func at(_ seconds: Double) -> ContinuousClock.Instant { t0.advanced(by: .seconds(seconds)) }
    private static func press(_ s: GlobalShortcut, _ seconds: Double) -> ShortcutPress {
        ShortcutPress(shortcut: s, at: at(seconds))
    }
    private static func facts(
        _ state: TimerState, generation: Int = 1, latch: Bool = false, historyUnavailable: Bool = false
    ) -> ShortcutTimerFacts {
        ShortcutTimerFacts(state: state, segmentGeneration: generation,
                           isStartLatchHeld: latch, isHistoryUnavailable: historyUnavailable)
    }

    private static let focus = TimerState.focus(remaining: .seconds(600))
    private static let overtime = TimerState.overtime(elapsed: .seconds(30))
    private static let shortBreak = TimerState.breakRunning(.shortBreak, remaining: .seconds(200))
    private static let pausedFocus = TimerState.paused(Paused(segment: .focus, remaining: .seconds(600)))
    private static let pausedBreak = TimerState.paused(Paused(segment: .longBreak, remaining: .seconds(600)))

    // MARK: AC-01 / AC-04 — start/pause per state

    @Test("start/pause does what the popover's control does, and refuses overtime (AC-01, AC-04)",
          arguments: [
            (TimerState.idle, ShortcutOutcome.perform(.startStoredLength, showsHistoryNotice: false)),
            (focus, .perform(.pause, showsHistoryNotice: false)),
            (shortBreak, .perform(.pause, showsHistoryNotice: false)),
            (pausedFocus, .perform(.resume, showsHistoryNotice: false)),
            (pausedBreak, .perform(.resume, showsHistoryNotice: false)),
            (.awaitingNext(next: .focus), .perform(.startNext, showsHistoryNotice: false)),
            (.awaitingNext(next: .shortBreak), .perform(.startNext, showsHistoryNotice: false)),
            (overtime, .refuse(.overtimeEndsWithFinishOrConvert)),
          ])
    func startPausePerState(state: TimerState, expected: ShortcutOutcome) {
        var sut = ShortcutPressInterpreter()
        #expect(sut.interpret(Self.press(.startPause, 0), facts: Self.facts(state)) == expected)
    }

    @Test("finish refuses where the popover offers no finish, with the reason (AC-04)",
          arguments: [
            (TimerState.idle, ShortcutRefusal.noFocusToFinish),
            (.awaitingNext(next: .focus), .noFocusToFinish),
            (pausedFocus, .resumeBeforeFinishing),
            (shortBreak, .breakIsNotFinished),
            (pausedBreak, .breakIsNotFinished),
          ])
    func finishRefusals(state: TimerState, reason: ShortcutRefusal) {
        var sut = ShortcutPressInterpreter()
        #expect(sut.interpret(Self.press(.finish, 0), facts: Self.facts(state)) == .refuse(reason))
        #expect(sut.pendingFinish == nil)
    }

    @Test("every performed command is one the popover offers in that state")
    func neverMoreThanThePopover() {
        let states: [TimerState] = [.idle, Self.focus, Self.overtime, Self.shortBreak, Self.pausedFocus,
                                    Self.pausedBreak, .awaitingNext(next: .focus)]
        for state in states {
            for shortcut in GlobalShortcut.allCases {
                var sut = ShortcutPressInterpreter()
                // Two presses, so the finish's second press (the one that performs) is covered too.
                for second in [0.0, 0.5] {
                    if case .perform(let command, _) = sut.interpret(Self.press(shortcut, second), facts: Self.facts(state)) {
                        #expect(SessionAction.validActions(for: state).contains(command.sessionAction),
                                "\(command) is not offered in \(state)")
                    }
                }
            }
        }
    }

    // MARK: AC-02 — finish by two presses

    @Test("two finish presses within 2 s end a running focus early; in overtime they finish it (AC-02)",
          arguments: [(focus, ShortcutCommand.endEarly), (overtime, .finishOvertime)])
    func twoPressesFinish(state: TimerState, command: ShortcutCommand) {
        var sut = ShortcutPressInterpreter()
        let first = sut.interpret(Self.press(.finish, 0), facts: Self.facts(state))
        #expect(first == .armFinish(command))
        #expect(sut.pendingFinish != nil)
        let second = sut.interpret(Self.press(.finish, 2.0), facts: Self.facts(state))
        #expect(second == .perform(command, showsHistoryNotice: false))
        #expect(sut.pendingFinish == nil)
    }

    // MARK: AC-05 — lapse rules

    @Test("a second press more than 2 s later asks again instead of finishing (AC-05)")
    func lapsesAfterTwoSeconds() {
        var sut = ShortcutPressInterpreter()
        _ = sut.interpret(Self.press(.finish, 0), facts: Self.facts(Self.focus))
        #expect(sut.interpret(Self.press(.finish, 2.01), facts: Self.facts(Self.focus)) == .armFinish(.endEarly))
    }

    @Test("a start/pause press in between, accepted or refused, lapses the request (AC-05)",
          arguments: [focus, overtime])
    func startPausePressLapses(state: TimerState) {
        var sut = ShortcutPressInterpreter()
        _ = sut.interpret(Self.press(.finish, 0), facts: Self.facts(state))
        _ = sut.interpret(Self.press(.startPause, 0.3), facts: Self.facts(state))
        #expect(sut.pendingFinish == nil)
    }

    @Test("the roll into overtime between the presses lapses the request; the press asks again (AC-05)")
    func rollIntoOvertimeLapses() {
        var sut = ShortcutPressInterpreter()
        _ = sut.interpret(Self.press(.finish, 0), facts: Self.facts(Self.focus))
        #expect(sut.interpret(Self.press(.finish, 1), facts: Self.facts(Self.overtime)) == .armFinish(.finishOvertime))
    }

    @Test("a new segment of the same case between the presses lapses the request (AC-05)")
    func newSegmentLapses() {
        var sut = ShortcutPressInterpreter()
        _ = sut.interpret(Self.press(.finish, 0), facts: Self.facts(Self.focus, generation: 1))
        #expect(sut.interpret(Self.press(.finish, 1), facts: Self.facts(Self.focus, generation: 2)) == .armFinish(.endEarly))
    }

    @Test("a pause seen between the presses lapses the request even after a resume (AC-05)")
    func pauseObservedLapses() {
        var sut = ShortcutPressInterpreter()
        _ = sut.interpret(Self.press(.finish, 0), facts: Self.facts(Self.focus))
        #expect(sut.observe(Self.facts(Self.pausedFocus)) == true, "observing the pause reports the lapse")
        #expect(sut.observe(Self.facts(Self.focus)) == false, "nothing pending any more")
        #expect(sut.interpret(Self.press(.finish, 1), facts: Self.facts(Self.focus)) == .armFinish(.endEarly))
    }

    @Test("observing the same segment keeps the request; expiry reports the lapse once")
    func observeAndExpire() {
        var sut = ShortcutPressInterpreter()
        _ = sut.interpret(Self.press(.finish, 0), facts: Self.facts(Self.focus))
        #expect(sut.observe(Self.facts(.focus(remaining: .seconds(599)))) == false)
        #expect(sut.pendingFinish != nil)
        #expect(sut.expire(at: Self.at(2.0)) == false, "still completable at exactly 2 s")
        #expect(sut.expire(at: Self.at(2.01)) == true)
        #expect(sut.expire(at: Self.at(3)) == false)
        #expect(sut.pendingFinish == nil)
    }

    @Test("a lapsed request makes the press be handled afresh in the new state (AC-05)")
    func lapsedPressHandledAfresh() {
        var sut = ShortcutPressInterpreter()
        _ = sut.interpret(Self.press(.finish, 0), facts: Self.facts(Self.focus))
        #expect(sut.interpret(Self.press(.finish, 1), facts: Self.facts(.awaitingNext(next: .shortBreak)))
                == .refuse(.noFocusToFinish))
        #expect(sut.pendingFinish == nil)
    }

    // MARK: AC-10 — the reset latch

    @Test("a start while a reset holds the latch is refused; pause and resume are not starts (AC-10)",
          arguments: [
            (TimerState.idle, ShortcutOutcome.refuse(.startWaitsForReset)),
            (.awaitingNext(next: .focus), .refuse(.startWaitsForReset)),
            (pausedFocus, .perform(.resume, showsHistoryNotice: false)),
          ])
    func latchRefusesStarts(state: TimerState, expected: ShortcutOutcome) {
        var sut = ShortcutPressInterpreter()
        #expect(sut.interpret(Self.press(.startPause, 0), facts: Self.facts(state, latch: true)) == expected)
    }

    // MARK: AC-14 — history notice

    @Test("the history notice rides on every start/pause press that leaves a focus running (AC-14)",
          arguments: [
            (TimerState.idle, true),
            (.awaitingNext(next: .focus), true),
            (.awaitingNext(next: .shortBreak), false),
            (pausedFocus, true),
            (pausedBreak, false),
            (focus, false),
          ])
    func historyNotice(state: TimerState, shows: Bool) {
        var sut = ShortcutPressInterpreter()
        guard case .perform(_, let notice) = sut.interpret(Self.press(.startPause, 0),
                                                           facts: Self.facts(state, historyUnavailable: true)) else {
            Issue.record("expected a performed command in \(state)")
            return
        }
        #expect(notice == shows)
    }

    @Test("lapse drops a pending request and reports it once")
    func lapseDropsThePending() {
        var sut = ShortcutPressInterpreter()
        _ = sut.interpret(Self.press(.finish, 0), facts: Self.facts(Self.focus))
        #expect(sut.lapse() == true)
        #expect(sut.lapse() == false)
        #expect(sut.pendingFinish == nil)
    }
}
