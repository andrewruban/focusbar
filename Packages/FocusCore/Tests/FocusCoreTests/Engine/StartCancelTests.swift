import Foundation
import Testing

@testable import FocusCore

/// T6 — `start` and `cancel` with the input guard (AC-07) and illegal-transition no-op (AC-08).
@Suite("start & cancel")
struct StartCancelTests {

    @Test("start from idle latches 5, captures title, seeds live, enters focus")
    func startHappy() throws {
        var engine = TimerEngine(clock: TestClock())
        let settings = makeSettings(focus: .seconds(1500), overtime: true, autoStart: true)
        try engine.start(settings: settings, title: "deep-work block")

        #expect(engine.state == .focus(remaining: .seconds(1500)))
        #expect(engine.title == "deep-work block")
        #expect(engine.liveSettings == settings)
        #expect(engine.latched == engine.makeLatched(from: settings))
    }

    @Test("start with a nil title is allowed (AC-19 optional)")
    func startNoTitle() throws {
        var engine = TimerEngine(clock: TestClock())
        try engine.start(settings: makeSettings(), title: nil)
        #expect(engine.title == nil)
        #expect(engine.state == .focus(remaining: .seconds(1500)))
    }

    @Test("start throws on a non-positive focus duration and stays idle", arguments: [Duration.zero, .seconds(-5)])
    func startRejectsNonPositive(_ badFocus: Duration) {
        var engine = TimerEngine(clock: TestClock())
        #expect(throws: TimerError.nonPositiveFocusDuration) {
            try engine.start(settings: makeSettings(focus: badFocus), title: nil)
        }
        #expect(engine.state == .idle)
    }

    @Test("start outside idle is a silent no-op — no re-latch, no title change")
    func startNoOpOutsideIdle() throws {
        var engine = TimerEngine(clock: TestClock())
        try engine.start(settings: makeSettings(focus: .seconds(100)), title: "first")
        try engine.start(settings: makeSettings(focus: .seconds(999)), title: "second")
        #expect(engine.state == .focus(remaining: .seconds(100)))
        #expect(engine.title == "first")
    }

    @Test("cancel from focus returns to idle, resets the tally, records nothing")
    func cancelFromFocus() throws {
        var engine = TimerEngine(clock: TestClock())
        try engine.start(settings: makeSettings(), title: "x")
        engine.cancel()
        #expect(engine.state == .idle)
        #expect(engine.cycle.longBreakTally == 0)
        #expect(engine.title == nil)
    }

    @Test("cancel from idle is a no-op")
    func cancelFromIdle() {
        var engine = TimerEngine(clock: TestClock())
        engine.cancel()
        #expect(engine.state == .idle)
    }
}
