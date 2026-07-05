import Foundation
import Testing

@testable import FocusCore

/// T7 — `tick` advance: countdown, zero-crossing to overtime or completion, break completion,
/// and the backward-clock clamp (AC-02/03/09/11/12).
@Suite("tick advance")
struct TickTests {

    private let d0 = Date(timeIntervalSince1970: 1000)

    // MARK: Countdown (AC-02)

    @Test("focus counts down by the clock delta")
    func focusCountsDown() throws {
        let clock = TestClock(now: d0)
        var engine = TimerEngine(clock: clock)
        try engine.start(settings: makeSettings(focus: .seconds(100)), title: nil)

        clock.advance(by: .seconds(30))
        #expect(engine.tick() == nil)
        #expect(engine.state == .focus(remaining: .seconds(70)))

        clock.advance(by: .seconds(50))
        _ = engine.tick()
        #expect(engine.state == .focus(remaining: .seconds(20)))
    }

    // MARK: Zero-crossing → overtime (AC-02)

    @Test("focus at zero with overtime on enters overtime counting up")
    func zeroCrossingIntoOvertime() throws {
        let clock = TestClock(now: d0)
        var engine = TimerEngine(clock: clock)
        try engine.start(settings: makeSettings(focus: .seconds(100), overtime: true), title: nil)

        clock.advance(by: .seconds(100))
        #expect(engine.tick() == nil)
        #expect(engine.state == .overtime(elapsed: .zero))

        clock.advance(by: .seconds(20))
        #expect(engine.tick() == nil)
        #expect(engine.state == .overtime(elapsed: .seconds(20)))
    }

    @Test("overshooting the zero-crossing counts the excess as overtime")
    func overshootIntoOvertime() throws {
        let clock = TestClock(now: d0)
        var engine = TimerEngine(clock: clock)
        try engine.start(settings: makeSettings(focus: .seconds(100), overtime: true), title: nil)

        clock.advance(by: .seconds(130))
        _ = engine.tick()
        #expect(engine.state == .overtime(elapsed: .seconds(30)))
    }

    // MARK: Zero-crossing → completion (AC-03/09)

    @Test("focus at zero with overtime off emits actual=planned, tally++, awaits next break")
    func zeroCrossingCompletes() throws {
        let clock = TestClock(now: d0)
        var engine = TimerEngine(clock: clock)
        try engine.start(settings: makeSettings(focus: .seconds(100), overtime: false), title: "deep-work block")

        clock.advance(by: .seconds(100))
        let emitted = engine.tick()
        let session = try #require(emitted)
        #expect(session.planned == .seconds(100))
        #expect(session.actual == .seconds(100))
        #expect(session.overtime == .zero)
        #expect(session.title == "deep-work block")
        #expect(engine.cycle.longBreakTally == 1)
        #expect(engine.state == .awaitingNext(next: .shortBreak))
    }

    @Test("overshooting an overtime-off completion still reports actual=planned (no overshoot leak)")
    func completionClampsActual() throws {
        let clock = TestClock(now: d0)
        var engine = TimerEngine(clock: clock)
        try engine.start(settings: makeSettings(focus: .seconds(100), overtime: false), title: nil)

        clock.advance(by: .seconds(150))
        let emitted = engine.tick()
        let session = try #require(emitted)
        #expect(session.actual == .seconds(100))
        #expect(session.overtime == .zero)
    }

    @Test("the threshold'th focus completion queues a long break")
    func completionQueuesLongBreak() {
        let clock = TestClock(now: d0)
        // tally already 3, threshold 4 → this completion makes it 4 → long break.
        var engine = TimerEngine(
            clock: clock,
            state: .focus(remaining: .seconds(10)),
            latched: makeLatched(threshold: 4, overtime: false),
            cycle: makeCycle(segment: .focus, tally: 3),
            title: nil,
            anchoredAt: d0
        )
        clock.advance(by: .seconds(10))
        _ = engine.tick()
        #expect(engine.cycle.longBreakTally == 4)
        #expect(engine.state == .awaitingNext(next: .longBreak))
    }

    // MARK: Break completion (AC-12)

    @Test("break at zero completes with no emit, awaiting the next focus")
    func breakCompletes() {
        let clock = TestClock(now: d0)
        var engine = TimerEngine(
            clock: clock,
            state: .breakRunning(.shortBreak, remaining: .seconds(300)),
            latched: makeLatched(),
            cycle: makeCycle(segment: .shortBreak),
            title: nil,
            anchoredAt: d0
        )
        clock.advance(by: .seconds(300))
        #expect(engine.tick() == nil)
        #expect(engine.state == .awaitingNext(next: .focus))
    }

    @Test("break counts down before zero")
    func breakCountsDown() {
        let clock = TestClock(now: d0)
        var engine = TimerEngine(
            clock: clock,
            state: .breakRunning(.longBreak, remaining: .seconds(300)),
            latched: makeLatched(),
            cycle: makeCycle(segment: .longBreak),
            title: nil,
            anchoredAt: d0
        )
        clock.advance(by: .seconds(100))
        _ = engine.tick()
        #expect(engine.state == .breakRunning(.longBreak, remaining: .seconds(200)))
    }

    // MARK: Backward clock (AC-11)

    @Test("a reversed clock never grows focus remaining")
    func backwardClockFocus() throws {
        let clock = TestClock(now: d0)
        var engine = TimerEngine(clock: clock)
        try engine.start(settings: makeSettings(focus: .seconds(100)), title: nil)

        clock.advance(by: .seconds(30))
        _ = engine.tick()
        #expect(engine.state == .focus(remaining: .seconds(70)))

        clock.reverse(by: .seconds(50))   // now behind the anchor
        _ = engine.tick()
        #expect(engine.state == .focus(remaining: .seconds(70)))   // unchanged, not grown
    }

    @Test("a reversed clock never shrinks overtime")
    func backwardClockOvertime() {
        let clock = TestClock(now: d0)
        var engine = TimerEngine(
            clock: clock,
            state: .overtime(elapsed: .seconds(20)),
            latched: makeLatched(overtime: true),
            cycle: makeCycle(),
            title: nil,
            anchoredAt: d0
        )
        clock.reverse(by: .seconds(40))
        _ = engine.tick()
        #expect(engine.state == .overtime(elapsed: .seconds(20)))   // unchanged, not shrunk
    }

    // MARK: No-op states (AC-08 via tick)

    @Test("tick is a no-op in idle / awaitingNext / paused")
    func tickNoOpStates() {
        let clock = TestClock(now: d0)

        var idle = TimerEngine(clock: clock)
        #expect(idle.tick() == nil)
        #expect(idle.state == .idle)

        var awaiting = TimerEngine(clock: clock, state: .awaitingNext(next: .focus), latched: makeLatched(), cycle: makeCycle(), title: nil, anchoredAt: d0)
        clock.advance(by: .seconds(100))
        #expect(awaiting.tick() == nil)
        #expect(awaiting.state == .awaitingNext(next: .focus))

        var paused = TimerEngine(clock: clock, state: .paused(Paused(segment: .focus, remaining: .seconds(50))), latched: makeLatched(), cycle: makeCycle(), title: nil, anchoredAt: d0)
        clock.advance(by: .seconds(100))
        #expect(paused.tick() == nil)
        #expect(paused.state == .paused(Paused(segment: .focus, remaining: .seconds(50))))
    }
}
