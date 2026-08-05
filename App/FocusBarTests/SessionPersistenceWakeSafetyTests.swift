import Testing
import Foundation
import FocusCore
@testable import FocusBar

/// Wake realignment re-read the store and reconciled whatever it found over the live engine state.
/// Writes are best-effort, so after a failed transition write the stored row LAGS the engine:
/// disk full -> the Engineer starts a focus (write fails) -> the lid closes -> on wake the
/// coordinator reconciled the previously-stored idle snapshot and destroyed the running session,
/// silently, because wake queues no notice by design. That contradicts AC-10's "the timer keeps
/// running correctly in memory" (review 2026-08-05, F06).
@MainActor
@Suite("Wake never clobbers a live session (AC-02/AC-10, F06)")
struct SessionPersistenceWakeSafetyTests {

    @Test("a wake after a failed transition write leaves the running focus intact")
    func wakeAfterFailedWriteKeepsSession() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        let store = SpySessionStoring()
        // The store still holds the pre-session idle state — the lagging row.
        await store.setStubbedSnapshot(makeAppSnapshot(state: .idle, capturedAt: clock.now))

        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)

        // The volume goes read-only, then the Engineer starts a focus. The write fails.
        await store.setShouldThrowOnWrite(true)
        controller.start(focusDuration: .seconds(1500), title: "deep work")
        try await Task.sleep(for: .milliseconds(30))
        #expect(coordinator.consecutiveFailures >= 1, "the failed transition write must have been counted")

        // The Mac sleeps 60s and wakes.
        clock.advance(by: .seconds(60))
        await coordinator.realignAfterWake()

        // The session must still be here. Losing it is the one outcome AC-10 forbids outright.
        if case .focus = controller.state {} else {
            Issue.record("the running focus was destroyed by wake realignment; state = \(controller.state)")
        }
    }

    @Test("a wake with a healthy store still aligns across the sleep (AC-02 is not weakened)")
    func wakeStillAlignsWhenStoreIsHealthy() async throws {
        let clock = TestClock(now: Date(timeIntervalSince1970: 1_700_000_000))
        let controller = SessionController(clock: clock)
        let store = SpySessionStoring()
        // A focus captured 500s ago with 1500s remaining -> 1000s remaining now.
        await store.setStubbedSnapshot(makeAppSnapshot(
            state: .focus(remaining: .seconds(1500)),
            capturedAt: Date(timeIntervalSince1970: 1_699_999_500)
        ))

        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)
        await coordinator.realignAfterWake()

        if case .focus(let remaining) = controller.state {
            #expect(remaining.asTestSeconds == 1000, "wake must still reflect real elapsed time")
        } else {
            Issue.record("expected .focus after a healthy wake, got \(controller.state)")
        }
    }

    @Test("a wake whose store read fails does not reset the running session")
    func wakeWithFailedReadKeepsSession() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        let store = SpySessionStoring()
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)

        controller.start(focusDuration: .seconds(1500), title: nil)
        try await Task.sleep(for: .milliseconds(30))

        await store.setStubbedLoadError(SpySessionStoring.UnreadableSnapshot())
        clock.advance(by: .seconds(60))
        await coordinator.realignAfterWake()

        if case .focus = controller.state {} else {
            Issue.record("a failed read at wake must not reset the session; state = \(controller.state)")
        }
    }
}

/// App-layer snapshot builder (the FocusData one lives in the package's own test target).
func makeAppSnapshot(
    schemaVersion: Int = TimerEngine.currentSchemaVersion,
    state: TimerState = .idle,
    capturedAt: Instant = Date(timeIntervalSince1970: 1_700_000_000),
    overtimeEnabled: Bool = true
) -> Snapshot {
    Snapshot(
        schemaVersion: schemaVersion,
        state: state,
        latched: LatchedSettings(
            focusDuration: .seconds(1500),
            shortBreakDuration: .seconds(300),
            longBreakDuration: .seconds(900),
            focusesBeforeLongBreak: 4,
            overtimeEnabled: overtimeEnabled
        ),
        cycle: Cycle(currentSegment: .focus, longBreakTally: 0, position: .focusPhase),
        capturedAt: capturedAt,
        title: nil
    )
}
