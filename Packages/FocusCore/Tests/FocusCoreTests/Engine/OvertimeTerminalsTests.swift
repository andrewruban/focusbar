import Foundation
import Testing

@testable import FocusCore

/// T9 — overtime terminals (`finishOvertime`, `convertToBreak`) and early end (`endFocus`)
/// (AC-09/13/16/17).
@Suite("overtime terminals & early end")
struct OvertimeTerminalsTests {

    private let d0 = Date(timeIntervalSince1970: 1000)

    private func engineInOvertime(accrued: Duration, tally: Int = 0, clock: TestClock) -> TimerEngine {
        TimerEngine(
            clock: clock,
            state: .overtime(elapsed: accrued),
            latched: makeLatched(longBreak: .seconds(900), threshold: 4, overtime: true),
            cycle: makeCycle(tally: tally),
            title: "deep-work block",
            anchoredAt: d0
        )
    }

    @Test("finishOvertime records actual=planned+overtime, tally++, rests in awaitingNext")
    func finishOvertimeRecords() throws {
        let clock = TestClock(now: d0)
        var engine = TimerEngine(clock: clock)
        try engine.start(settings: makeSettings(focus: .seconds(100), overtime: true), title: "deep-work block")
        clock.advance(by: .seconds(100))
        _ = engine.tick()                    // → overtime(0)
        clock.advance(by: .seconds(25))

        let emitted = engine.finishOvertime()
        let session = try #require(emitted)
        #expect(session.planned == .seconds(100))
        #expect(session.overtime == .seconds(25))
        #expect(session.actual == .seconds(125))
        #expect(session.title == "deep-work block")
        #expect(engine.cycle.longBreakTally == 1)
        #expect(engine.state == .awaitingNext(next: .shortBreak))
    }

    @Test("convertToBreak records like finish, tally++, opens the break immediately")
    func convertToBreakOpensBreak() throws {
        let clock = TestClock(now: d0)
        var engine = TimerEngine(clock: clock)
        try engine.start(settings: makeSettings(focus: .seconds(100), shortBreak: .seconds(300), overtime: true), title: nil)
        clock.advance(by: .seconds(100))
        _ = engine.tick()
        clock.advance(by: .seconds(25))

        let emitted = engine.convertToBreak()
        let session = try #require(emitted)
        #expect(session.actual == .seconds(125))
        #expect(session.overtime == .seconds(25))
        #expect(engine.cycle.longBreakTally == 1)
        #expect(engine.state == .breakRunning(.shortBreak, remaining: .seconds(300)))
    }

    @Test("convertToBreak into a long break resets the tally")
    func convertToLongBreakResetsTally() {
        let clock = TestClock(now: d0)
        var engine = engineInOvertime(accrued: .seconds(10), tally: 3, clock: clock)   // tally 3, threshold 4
        let emitted = engine.convertToBreak()   // tally → 4 → long break → reset to 0
        #expect(emitted != nil)
        #expect(engine.state == .breakRunning(.longBreak, remaining: .seconds(900)))
        #expect(engine.cycle.longBreakTally == 0)
    }

    @Test("endFocus records a partial (actual<planned, overtime=0) without counting the tally")
    func endFocusPartial() throws {
        let clock = TestClock(now: d0)
        var engine = TimerEngine(clock: clock)
        try engine.start(settings: makeSettings(focus: .seconds(100), overtime: false), title: "deep-work block")
        clock.advance(by: .seconds(30))

        let emitted = engine.endFocus()
        let session = try #require(emitted)
        #expect(session.planned == .seconds(100))
        #expect(session.actual == .seconds(30))
        #expect(session.overtime == .zero)
        #expect(session.actual < session.planned)
        #expect(engine.cycle.longBreakTally == 0)          // NOT incremented (AC-17)
        #expect(engine.state == .awaitingNext(next: .shortBreak))
    }

    @Test("terminals are no-ops outside their valid source state (AC-08)")
    func terminalsNoOpOutsideSource() throws {
        let clock = TestClock(now: d0)
        var engine = TimerEngine(clock: clock)
        try engine.start(settings: makeSettings(focus: .seconds(100), overtime: true), title: nil)   // .focus
        #expect(engine.finishOvertime() == nil)            // finish not valid from focus
        #expect(engine.convertToBreak() == nil)            // convert not valid from focus
        #expect(engine.state == .focus(remaining: .seconds(100)))

        var over = engineInOvertime(accrued: .seconds(5), clock: clock)
        #expect(over.endFocus() == nil)                    // endFocus not valid from overtime
        #expect(over.state == .overtime(elapsed: .seconds(5)))
    }
}
