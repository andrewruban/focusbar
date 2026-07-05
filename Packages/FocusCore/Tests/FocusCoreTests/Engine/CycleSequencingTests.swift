import Foundation
import Testing

@testable import FocusCore

/// T10 — `startNext`, long-vs-short break selection, and auto-start ON chaining
/// (AC-04/05/07/15).
@Suite("cycle sequencing & auto-start")
struct CycleSequencingTests {

    private let d0 = Date(timeIntervalSince1970: 1000)

    // MARK: startNext (AC-04/05/07)

    @Test("startNext opens the awaited short break")
    func startNextOpensShortBreak() throws {
        let clock = TestClock(now: d0)
        var engine = TimerEngine(clock: clock)
        try engine.start(settings: makeSettings(focus: .seconds(100), shortBreak: .seconds(300), overtime: false, autoStart: false), title: nil)
        clock.advance(by: .seconds(100))
        _ = engine.tick()
        #expect(engine.state == .awaitingNext(next: .shortBreak))

        try engine.startNext()
        #expect(engine.state == .breakRunning(.shortBreak, remaining: .seconds(300)))
    }

    @Test("startNext opens a long break when the tally reached the threshold and resets it")
    func startNextOpensLongBreakAndResets() throws {
        let clock = TestClock(now: d0)
        var engine = TimerEngine(
            clock: clock,
            state: .awaitingNext(next: .longBreak),
            latched: makeLatched(longBreak: .seconds(900), threshold: 4),
            cycle: makeCycle(tally: 4),
            title: nil,
            anchoredAt: d0
        )
        try engine.startNext()
        #expect(engine.state == .breakRunning(.longBreak, remaining: .seconds(900)))
        #expect(engine.cycle.longBreakTally == 0)
    }

    @Test("startNext opens a focus after a break, latching live settings")
    func startNextOpensFocus() throws {
        let clock = TestClock(now: d0)
        var engine = TimerEngine(
            clock: clock,
            state: .awaitingNext(next: .focus),
            latched: makeLatched(),
            cycle: makeCycle(segment: .shortBreak),
            title: nil,
            anchoredAt: d0
        )
        engine.updateSettings(makeSettings(focus: .seconds(1500)))
        try engine.startNext()
        #expect(engine.state == .focus(remaining: .seconds(1500)))
    }

    @Test("startNext focus-open with a non-positive duration throws and stays awaiting (AC-07)")
    func startNextFocusGuard() {
        let clock = TestClock(now: d0)
        var engine = TimerEngine(
            clock: clock,
            state: .awaitingNext(next: .focus),
            latched: makeLatched(),
            cycle: makeCycle(segment: .shortBreak),
            title: nil,
            anchoredAt: d0
        )
        engine.updateSettings(makeSettings(focus: .zero))
        #expect(throws: TimerError.nonPositiveFocusDuration) {
            try engine.startNext()
        }
        #expect(engine.state == .awaitingNext(next: .focus))
    }

    @Test("startNext is a no-op outside awaitingNext")
    func startNextNoOp() throws {
        let clock = TestClock(now: d0)
        var engine = TimerEngine(clock: clock)
        try engine.start(settings: makeSettings(focus: .seconds(100)), title: nil)
        try engine.startNext()
        #expect(engine.state == .focus(remaining: .seconds(100)))
    }

    // MARK: Auto-start chaining (AC-15)

    @Test("auto-start on: an overtime-off focus completion chains straight into the break")
    func autoStartChainsFocusToBreak() throws {
        let clock = TestClock(now: d0)
        var engine = TimerEngine(clock: clock)
        try engine.start(settings: makeSettings(focus: .seconds(100), shortBreak: .seconds(300), overtime: false, autoStart: true), title: nil)
        clock.advance(by: .seconds(100))
        let emitted = engine.tick()
        #expect(emitted != nil)                                       // still records the focus
        #expect(engine.state == .breakRunning(.shortBreak, remaining: .seconds(300)))
    }

    @Test("auto-start on: a break completion chains straight into the next focus")
    func autoStartChainsBreakToFocus() throws {
        let clock = TestClock(now: d0)
        var engine = TimerEngine(clock: clock)
        try engine.start(settings: makeSettings(focus: .seconds(100), shortBreak: .seconds(300), overtime: false, autoStart: true), title: nil)
        clock.advance(by: .seconds(100))
        _ = engine.tick()                                            // → breakRunning(short, 300)
        clock.advance(by: .seconds(300))
        #expect(engine.tick() == nil)                                // break records nothing
        #expect(engine.state == .focus(remaining: .seconds(100)))    // chained into next focus
    }

    @Test("auto-start on: finishOvertime chains into the break")
    func autoStartChainsFinishOvertime() throws {
        let clock = TestClock(now: d0)
        var engine = TimerEngine(clock: clock)
        try engine.start(settings: makeSettings(focus: .seconds(100), shortBreak: .seconds(300), overtime: true, autoStart: true), title: nil)
        clock.advance(by: .seconds(120))
        _ = engine.tick()                                            // → overtime(20)
        let emitted = engine.finishOvertime()
        #expect(emitted != nil)
        #expect(engine.state == .breakRunning(.shortBreak, remaining: .seconds(300)))
    }

    @Test("auto-start on: a non-positive next focus duration refuses the chain and rests")
    func autoStartRefusesNonPositiveFocus() throws {
        let clock = TestClock(now: d0)
        var engine = TimerEngine(clock: clock)
        try engine.start(settings: makeSettings(focus: .seconds(100), shortBreak: .seconds(300), overtime: false, autoStart: true), title: nil)
        clock.advance(by: .seconds(100))
        _ = engine.tick()                                            // → breakRunning(short, 300)
        engine.updateSettings(makeSettings(focus: .zero, shortBreak: .seconds(300), autoStart: true))
        clock.advance(by: .seconds(300))
        #expect(engine.tick() == nil)
        #expect(engine.state == .awaitingNext(next: .focus))         // refused, rests (no livelock)
    }

    @Test("endFocus is NOT an auto-start boundary — it rests even with auto-start on")
    func endFocusNotAutoStartBoundary() throws {
        let clock = TestClock(now: d0)
        var engine = TimerEngine(clock: clock)
        try engine.start(settings: makeSettings(focus: .seconds(100), overtime: false, autoStart: true), title: nil)
        clock.advance(by: .seconds(30))
        _ = engine.endFocus()
        #expect(engine.state == .awaitingNext(next: .shortBreak))
    }
}
