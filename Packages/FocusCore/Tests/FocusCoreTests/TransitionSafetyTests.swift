import Foundation
import Testing

@testable import FocusCore

/// T12 — exhaustive state-machine safety (AC-08 / QG-2): every command issued in every
/// representative state completes without trapping and leaves the engine in a defined state, and
/// every illegal command is a silent no-op.
@Suite("KPI — transition safety")
struct TransitionSafetyTests {

    private let d0 = Date(timeIntervalSince1970: 1000)

    static let representativeStates: [TimerState] = [
        .idle,
        .focus(remaining: .seconds(50)),
        .overtime(elapsed: .seconds(10)),
        .breakRunning(.shortBreak, remaining: .seconds(50)),
        .breakRunning(.longBreak, remaining: .seconds(50)),
        .paused(Paused(segment: .focus, remaining: .seconds(50))),
        .paused(Paused(segment: .shortBreak, remaining: .seconds(50))),
        .awaitingNext(next: .shortBreak),
        .awaitingNext(next: .focus),
    ]

    private func freshEngine(in state: TimerState) -> TimerEngine {
        var engine = TimerEngine(
            clock: TestClock(now: d0),
            state: state,
            latched: makeLatched(overtime: true),
            cycle: makeCycle(tally: 1),
            title: "deep-work block",
            anchoredAt: d0
        )
        engine.updateSettings(makeSettings(overtime: true, autoStart: false))
        return engine
    }

    private func isDefined(_ state: TimerState) -> Bool {
        switch state {
        case .idle, .focus, .overtime, .breakRunning, .paused, .awaitingNext:
            return true
        }
    }

    /// Apply every command to a fresh engine in `state`; the engine must survive and stay defined.
    private func exerciseAllCommands(in state: TimerState) {
        var e0 = freshEngine(in: state); try? e0.start(settings: makeSettings(), title: "x"); #expect(isDefined(e0.state))
        var e1 = freshEngine(in: state); _ = e1.tick(); #expect(isDefined(e1.state))
        var e2 = freshEngine(in: state); e2.pause(); #expect(isDefined(e2.state))
        var e3 = freshEngine(in: state); e3.resume(); #expect(isDefined(e3.state))
        var e4 = freshEngine(in: state); _ = e4.endFocus(); #expect(isDefined(e4.state))
        var e5 = freshEngine(in: state); _ = e5.finishOvertime(); #expect(isDefined(e5.state))
        var e6 = freshEngine(in: state); _ = e6.convertToBreak(); #expect(isDefined(e6.state))
        var e7 = freshEngine(in: state); try? e7.startNext(); #expect(isDefined(e7.state))
        var e8 = freshEngine(in: state); e8.cancel(); #expect(isDefined(e8.state))
        var e9 = freshEngine(in: state); _ = e9.reconcile(e9.snapshot()); #expect(isDefined(e9.state))
        var e10 = freshEngine(in: state); e10.updateSettings(makeSettings()); #expect(isDefined(e10.state))
        let e11 = freshEngine(in: state); _ = e11.snapshot(); #expect(isDefined(e11.state))
    }

    @Test("every command in every representative state stays defined and never traps", arguments: representativeStates)
    func exhaustiveTransitions(_ state: TimerState) {
        exerciseAllCommands(in: state)
    }

    // MARK: Illegal transitions are silent no-ops (AC-08)

    @Test("pause is a no-op outside focus/breakRunning")
    func pauseNoOp() {
        for state in [TimerState.idle, .overtime(elapsed: .seconds(10)), .awaitingNext(next: .focus), .paused(Paused(segment: .focus, remaining: .seconds(50)))] {
            var e = freshEngine(in: state)
            e.pause()
            #expect(e.state == state)
        }
    }

    @Test("resume is a no-op outside paused")
    func resumeNoOp() {
        for state in [TimerState.idle, .focus(remaining: .seconds(50)), .overtime(elapsed: .seconds(10)), .awaitingNext(next: .focus)] {
            var e = freshEngine(in: state)
            e.resume()
            #expect(e.state == state)
        }
    }

    @Test("finishOvertime/convertToBreak are no-ops outside overtime, endFocus outside focus")
    func terminalNoOps() {
        for state in [TimerState.idle, .focus(remaining: .seconds(50)), .breakRunning(.shortBreak, remaining: .seconds(50)), .awaitingNext(next: .focus)] {
            var e = freshEngine(in: state)
            #expect(e.finishOvertime() == nil)
            #expect(e.convertToBreak() == nil)
            #expect(e.state == state)
        }
        for state in [TimerState.idle, .overtime(elapsed: .seconds(10)), .awaitingNext(next: .focus)] {
            var e = freshEngine(in: state)
            #expect(e.endFocus() == nil)
            #expect(e.state == state)
        }
    }

    @Test("startNext is a no-op outside awaitingNext")
    func startNextNoOp() throws {
        for state in [TimerState.idle, .focus(remaining: .seconds(50)), .overtime(elapsed: .seconds(10)), .breakRunning(.longBreak, remaining: .seconds(50))] {
            var e = freshEngine(in: state)
            try e.startNext()
            #expect(e.state == state)
        }
    }
}
