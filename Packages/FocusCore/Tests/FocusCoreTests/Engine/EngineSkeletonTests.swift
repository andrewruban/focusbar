import Foundation
import Testing

@testable import FocusCore

/// T5 — the engine skeleton: starts idle, `snapshot()` stamps `capturedAt = clock.now`,
/// `updateSettings` replaces live settings without a transition, the latch helper embeds the five
/// settings, and the elapsed helper clamps a backward clock to zero (AC-08/AC-11).
@Suite("TimerEngine skeleton")
struct EngineSkeletonTests {

    @Test("Engine starts idle with schema version 1")
    func startsIdle() {
        let engine = TimerEngine(clock: TestClock())
        #expect(engine.state == .idle)
        #expect(TimerEngine.currentSchemaVersion == 1)
    }

    @Test("snapshot() stamps capturedAt = clock.now and reflects idle state")
    func snapshotStampsNow() {
        let clock = TestClock(now: Date(timeIntervalSince1970: 500))
        let engine = TimerEngine(clock: clock)
        let snap = engine.snapshot()
        #expect(snap.capturedAt == Date(timeIntervalSince1970: 500))
        #expect(snap.state == .idle)
        #expect(snap.schemaVersion == 1)
    }

    @Test("updateSettings replaces live settings without a transition")
    func updateSettingsNoTransition() {
        var engine = TimerEngine(clock: TestClock())
        let settings = makeSettings(focus: .seconds(10))
        engine.updateSettings(settings)
        #expect(engine.state == .idle)
        #expect(engine.liveSettings == settings)
    }

    @Test("segment-entry latch embeds the five settings")
    func latchEmbedsFive() {
        let engine = TimerEngine(clock: TestClock())
        let settings = makeSettings(
            focus: .seconds(1), shortBreak: .seconds(2), longBreak: .seconds(3),
            threshold: 7, overtime: true, autoStart: true
        )
        let latched = engine.makeLatched(from: settings)
        #expect(latched.focusDuration == .seconds(1))
        #expect(latched.shortBreakDuration == .seconds(2))
        #expect(latched.longBreakDuration == .seconds(3))
        #expect(latched.focusesBeforeLongBreak == 7)
        #expect(latched.overtimeEnabled)
        // `autoStartEnabled` is deliberately not a field of LatchedSettings — a compile-time guarantee.
    }

    @Test("elapsed helper is positive forward, clamped to zero on a backward clock")
    func elapsedClamps() {
        let clock = TestClock(now: Date(timeIntervalSince1970: 1000))
        let engine = TimerEngine(clock: clock)
        #expect(engine.clampedElapsed(since: Date(timeIntervalSince1970: 940)) == .seconds(60))
        #expect(engine.clampedElapsed(since: Date(timeIntervalSince1970: 1100)) == .zero)
    }
}
