import Foundation
import Testing

@testable import FocusCore

/// T8 — `pause` / `resume` for focus and break (AC-06/08/20).
@Suite("pause & resume")
struct PauseResumeTests {

    private let d0 = Date(timeIntervalSince1970: 1000)

    @Test("pause on focus freezes remaining and is time-invariant across an advanced clock")
    func pauseFocusTimeInvariant() throws {
        let clock = TestClock(now: d0)
        var engine = TimerEngine(clock: clock)
        try engine.start(settings: makeSettings(focus: .seconds(100)), title: nil)

        clock.advance(by: .seconds(30))
        _ = engine.tick()
        #expect(engine.state == .focus(remaining: .seconds(70)))

        engine.pause()
        #expect(engine.state == .paused(Paused(segment: .focus, remaining: .seconds(70))))

        clock.advance(by: .seconds(1000))
        #expect(engine.tick() == nil)
        #expect(engine.state == .paused(Paused(segment: .focus, remaining: .seconds(70))))
    }

    @Test("pause settles the un-ticked elapsed into the frozen remaining")
    func pauseSettlesElapsed() throws {
        let clock = TestClock(now: d0)
        var engine = TimerEngine(clock: clock)
        try engine.start(settings: makeSettings(focus: .seconds(100)), title: nil)

        clock.advance(by: .seconds(40))   // no tick before pause
        engine.pause()
        #expect(engine.state == .paused(Paused(segment: .focus, remaining: .seconds(60))))
    }

    @Test("resume restores focus and excludes the paused span from the countdown")
    func resumeFocusExcludesPausedSpan() throws {
        let clock = TestClock(now: d0)
        var engine = TimerEngine(clock: clock)
        try engine.start(settings: makeSettings(focus: .seconds(100)), title: nil)

        clock.advance(by: .seconds(30))
        _ = engine.tick()
        engine.pause()
        clock.advance(by: .seconds(1000))   // paused span — must not count
        engine.resume()
        #expect(engine.state == .focus(remaining: .seconds(70)))

        clock.advance(by: .seconds(10))
        _ = engine.tick()
        #expect(engine.state == .focus(remaining: .seconds(60)))
    }

    @Test("pause and resume during a break restore the exact break kind (AC-20)")
    func pauseResumeBreak() {
        let clock = TestClock(now: d0)
        var engine = TimerEngine(
            clock: clock,
            state: .breakRunning(.shortBreak, remaining: .seconds(300)),
            latched: makeLatched(),
            cycle: makeCycle(segment: .shortBreak),
            title: nil,
            anchoredAt: d0
        )
        clock.advance(by: .seconds(100))
        _ = engine.tick()
        #expect(engine.state == .breakRunning(.shortBreak, remaining: .seconds(200)))

        engine.pause()
        #expect(engine.state == .paused(Paused(segment: .shortBreak, remaining: .seconds(200))))

        engine.resume()
        #expect(engine.state == .breakRunning(.shortBreak, remaining: .seconds(200)))
    }

    @Test("resume restores the exact prior segment from Paused.segment")
    func resumeRestoresSegment() {
        let clock = TestClock(now: d0)
        var engine = TimerEngine(
            clock: clock,
            state: .paused(Paused(segment: .longBreak, remaining: .seconds(120))),
            latched: makeLatched(),
            cycle: makeCycle(segment: .longBreak),
            title: nil,
            anchoredAt: d0
        )
        engine.resume()
        #expect(engine.state == .breakRunning(.longBreak, remaining: .seconds(120)))
    }

    @Test("resume from idle is a no-op (AC-08)")
    func resumeNoOpFromIdle() {
        var engine = TimerEngine(clock: TestClock(now: d0))
        engine.resume()
        #expect(engine.state == .idle)
    }

    @Test("pause in overtime is a no-op — no pause in overtime")
    func pauseNoOpInOvertime() {
        let clock = TestClock(now: d0)
        var engine = TimerEngine(
            clock: clock,
            state: .overtime(elapsed: .seconds(20)),
            latched: makeLatched(overtime: true),
            cycle: makeCycle(),
            title: nil,
            anchoredAt: d0
        )
        engine.pause()
        #expect(engine.state == .overtime(elapsed: .seconds(20)))
    }
}
