import Testing
import Foundation
import FocusCore
@testable import FocusBar

/// T3 — global-hotkeys ADR-0002 / AC-05: a "press again to finish" request is armed against the
/// segment it was made in. `SessionController.segmentGeneration` names that segment: it moves once
/// per new segment on every path (command, tick, reconcile), and never within one.
@MainActor
@Suite("Segment generation (AC-05)")
struct SegmentGenerationTests {

    @Test("a start, a chained boundary and Start Next each begin exactly one new segment")
    func commandAndTickPathsBumpOncePerSegment() {
        let clock = TestClock()
        let sut = SessionController(clock: clock, tickInterval: .seconds(3600))
        sut.applyCommittedSettings(.mvpDefaults(focusDuration: .seconds(10)), isLaunchSeed: true)
        let g0 = sut.segmentGeneration

        sut.start(focusDuration: .seconds(10), title: nil)
        #expect(sut.segmentGeneration == g0 + 1, "a start begins a segment")

        clock.advance(by: .seconds(3))
        sut.tick()
        #expect(sut.segmentGeneration == g0 + 1, "a tick within the focus is not a new segment")

        sut.pause()
        #expect(sut.segmentGeneration == g0 + 1, "a pause continues the segment")
        sut.resume()
        #expect(sut.segmentGeneration == g0 + 1, "a resume continues the segment")

        sut.endEarly()   // focus → awaitingNext: the focus ended
        let afterEnd = sut.segmentGeneration
        #expect(afterEnd > g0 + 1)

        sut.startNext()  // awaitingNext → breakRunning
        #expect(sut.segmentGeneration == afterEnd + 1, "Start Next begins one new segment")
    }

    @Test("a focus rolling into overtime is the same segment")
    func overtimeRolloverIsNotANewSegment() {
        let clock = TestClock()
        let sut = SessionController(clock: clock, tickInterval: .seconds(3600))
        var settings = AppSettings.mvpDefaults(focusDuration: .seconds(5))
        settings = AppSettings(
            focusDuration: settings.focusDuration, shortBreakDuration: settings.shortBreakDuration,
            longBreakDuration: settings.longBreakDuration,
            focusesBeforeLongBreak: settings.focusesBeforeLongBreak,
            overtimeEnabled: true, autoStartEnabled: false
        )
        sut.applyCommittedSettings(settings, isLaunchSeed: true)
        sut.start(focusDuration: .seconds(5), title: nil)
        let started = sut.segmentGeneration

        clock.advance(by: .seconds(6))
        sut.tick()
        guard case .overtime = sut.state else {
            Issue.record("setup: expected overtime, got \(sut.state)")
            return
        }
        #expect(sut.segmentGeneration == started)
    }

    @Test("a reconcile always counts as a new segment, even onto the same case")
    func reconcileBumps() {
        let clock = TestClock()
        let sut = SessionController(clock: clock, tickInterval: .seconds(3600))
        sut.start(focusDuration: .seconds(1500), title: nil)
        let before = sut.segmentGeneration

        // Same case (.focus → .focus): a wake that crossed whole segments while asleep can land on
        // the case it left, so the case alone cannot tell the controller the segment is the same.
        sut.reconcile(makeSnapshot(state: .focus(remaining: .seconds(900)), capturedAt: clock.now))
        guard case .focus = sut.state else {
            Issue.record("setup: expected focus after reconcile, got \(sut.state)")
            return
        }
        #expect(sut.segmentGeneration == before + 1)
    }

    /// `refresh()` relies on a tick crossing at most one boundary: then every new segment a tick
    /// begins changes the case, and only `reconcile` needs `beginsNewSegment`. This pins that
    /// premise — even a tick after a stall longer than the focus plus its auto-started break lands
    /// in the break, not back in a focus.
    @Test("a tick after a long stall crosses one boundary and begins exactly one segment")
    func stalledTickCrossesOneBoundary() {
        let clock = TestClock()
        let sut = SessionController(clock: clock, tickInterval: .seconds(3600))
        let settings = AppSettings(
            focusDuration: .seconds(60), shortBreakDuration: .seconds(60), longBreakDuration: .seconds(120),
            focusesBeforeLongBreak: 4, overtimeEnabled: false, autoStartEnabled: true
        )
        sut.applyCommittedSettings(settings, isLaunchSeed: true)
        sut.start(focusDuration: .seconds(60), title: nil)
        let started = sut.segmentGeneration

        clock.advance(by: .seconds(150))
        sut.tick()

        guard case .breakRunning = sut.state else {
            Issue.record("a stalled tick must stop at the first boundary, got \(sut.state)")
            return
        }
        #expect(sut.segmentGeneration == started + 1)
    }
}
