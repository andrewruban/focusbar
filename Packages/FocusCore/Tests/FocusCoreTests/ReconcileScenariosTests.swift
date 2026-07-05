import Foundation
import Testing

@testable import FocusCore

/// T12 — relaunch + sleep/wake reconcile scenarios (AC-10/10b/11 / N1): ≥ 12 scenarios covering
/// each restore path, including a backward clock and a very long sleep.
@Suite("KPI — reconcile scenarios")
struct ReconcileScenariosTests {

    private static let base = Date(timeIntervalSince1970: 1_000_000)

    struct Scenario: Sendable, CustomStringConvertible {
        let name: String
        let state: TimerState
        let latched: LatchedSettings
        let capturedOffset: TimeInterval   // capturedAt = base + this
        let nowOffset: TimeInterval        // clock.now  = base + this
        let expected: TimerState
        let expectEmit: Bool
        var description: String { name }
    }

    static let overtimeOff = makeLatched(focus: .seconds(100), overtime: false)
    static let overtimeOn = makeLatched(focus: .seconds(100), overtime: true)

    static let scenarios: [Scenario] = [
        Scenario(name: "focus running, 30s elapsed", state: .focus(remaining: .seconds(100)),
                 latched: overtimeOff, capturedOffset: 0, nowOffset: 30,
                 expected: .focus(remaining: .seconds(70)), expectEmit: false),
        Scenario(name: "focus past zero, overtime on → overtime", state: .focus(remaining: .seconds(100)),
                 latched: overtimeOn, capturedOffset: 0, nowOffset: 120,
                 expected: .overtime(elapsed: .seconds(20)), expectEmit: false),
        Scenario(name: "focus past zero, overtime off → complete + emit", state: .focus(remaining: .seconds(100)),
                 latched: overtimeOff, capturedOffset: 0, nowOffset: 150,
                 expected: .awaitingNext(next: .shortBreak), expectEmit: true),
        Scenario(name: "overtime extends by elapsed", state: .overtime(elapsed: .seconds(20)),
                 latched: overtimeOn, capturedOffset: 0, nowOffset: 10,
                 expected: .overtime(elapsed: .seconds(30)), expectEmit: false),
        Scenario(name: "short break running", state: .breakRunning(.shortBreak, remaining: .seconds(300)),
                 latched: overtimeOff, capturedOffset: 0, nowOffset: 100,
                 expected: .breakRunning(.shortBreak, remaining: .seconds(200)), expectEmit: false),
        Scenario(name: "short break past deadline → awaiting focus", state: .breakRunning(.shortBreak, remaining: .seconds(300)),
                 latched: overtimeOff, capturedOffset: 0, nowOffset: 400,
                 expected: .awaitingNext(next: .focus), expectEmit: false),
        Scenario(name: "long break running, partial", state: .breakRunning(.longBreak, remaining: .seconds(900)),
                 latched: overtimeOff, capturedOffset: 0, nowOffset: 300,
                 expected: .breakRunning(.longBreak, remaining: .seconds(600)), expectEmit: false),
        Scenario(name: "paused survives a long sleep unchanged", state: .paused(Paused(segment: .focus, remaining: .seconds(50))),
                 latched: overtimeOff, capturedOffset: 0, nowOffset: 100_000,
                 expected: .paused(Paused(segment: .focus, remaining: .seconds(50))), expectEmit: false),
        Scenario(name: "awaitingNext survives a long sleep unchanged", state: .awaitingNext(next: .longBreak),
                 latched: overtimeOff, capturedOffset: 0, nowOffset: 100_000,
                 expected: .awaitingNext(next: .longBreak), expectEmit: false),
        Scenario(name: "idle unchanged", state: .idle,
                 latched: overtimeOff, capturedOffset: 0, nowOffset: 100_000,
                 expected: .idle, expectEmit: false),
        Scenario(name: "backward clock: future capturedAt preserves focus (no reset)", state: .focus(remaining: .seconds(100)),
                 latched: overtimeOff, capturedOffset: 50, nowOffset: 0,
                 expected: .focus(remaining: .seconds(100)), expectEmit: false),
        Scenario(name: "backward clock: future capturedAt preserves overtime", state: .overtime(elapsed: .seconds(20)),
                 latched: overtimeOn, capturedOffset: 50, nowOffset: 0,
                 expected: .overtime(elapsed: .seconds(20)), expectEmit: false),
        Scenario(name: "long sleep: overtime-off focus completes + emit", state: .focus(remaining: .seconds(100)),
                 latched: overtimeOff, capturedOffset: 0, nowOffset: 100_000,
                 expected: .awaitingNext(next: .shortBreak), expectEmit: true),
        Scenario(name: "long sleep: break completes", state: .breakRunning(.shortBreak, remaining: .seconds(300)),
                 latched: overtimeOff, capturedOffset: 0, nowOffset: 100_000,
                 expected: .awaitingNext(next: .focus), expectEmit: false),
    ]

    @Test("reconcile restores the expected state across relaunch/sleep scenarios", arguments: scenarios)
    func reconcileScenario(_ scenario: Scenario) {
        let clock = TestClock(now: Self.base.addingTimeInterval(scenario.nowOffset))
        var engine = TimerEngine(clock: clock)
        let snapshot = makeSnapshot(
            state: scenario.state,
            latched: scenario.latched,
            cycle: makeCycle(tally: 0),
            capturedAt: Self.base.addingTimeInterval(scenario.capturedOffset)
        )
        let emitted = engine.reconcile(snapshot)
        #expect(engine.state == scenario.expected)
        #expect((emitted != nil) == scenario.expectEmit)
    }

    @Test("there are at least 12 restore scenarios")
    func scenarioCount() {
        #expect(Self.scenarios.count >= 12)
    }
}
