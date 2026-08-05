import Testing
import Foundation
import SwiftData
import FocusCore
import FocusData
@testable import FocusBar

/// AC-03: "that completed focus is still present in the stored history with its planned, actual,
/// and overtime values and any title it was given."
///
/// AC-03 was the one AC with no SDD-AC trailer: tasks.json T6 claimed it, the commit did not, and
/// the only test of the live-completion path asserted against a spy that a record was *offered* —
/// no real store, no relaunch, and none of the three durations. Nothing anywhere asserted the
/// Duration <-> Double mapping survives a round trip, so swapping plannedSeconds/actualSeconds at
/// the write site kept the whole suite green (review 2026-08-05, F09).
@MainActor
@Suite("AC-03 — a completed focus survives a relaunch intact")
struct SessionPersistenceHistoryRoundTripTests {

    private func makeContainer() throws -> ModelContainer {
        return try makeTestContainer()
    }

    @Test("a focus finished live is read back after relaunch with every field intact")
    func completedFocusSurvivesRelaunchFieldForField() async throws {
        let container = try makeContainer()
        let store = SessionStore(container: container)
        let clock = TestClock()

        // --- session 1: run a focus to completion through the real store ---
        let controller = SessionController(clock: clock)
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)

        controller.start(focusDuration: .seconds(1500), title: "write the parser")
        try await Task.sleep(for: .milliseconds(20))
        clock.advance(by: .seconds(1800))       // 1500 planned + 300 overtime
        controller.tick()
        try await Task.sleep(for: .milliseconds(20))
        controller.finishOvertime()
        await coordinator.flushBeforeExit()     // drains the in-flight record write

        // --- session 2: a fresh controller + coordinator over the same store ---
        let relaunchedController = SessionController(clock: clock)
        let relaunched = SessionPersistenceCoordinator(store: store)
        relaunched.attach(to: relaunchedController)
        await relaunched.restore()

        let history = try await store.loadHistory()
        #expect(history.hadDamagedRecords == false)
        #expect(history.sessions.count == 1, "exactly one completed focus, surviving the relaunch")

        let record = try #require(history.sessions.first)
        #expect(record.title == "write the parser")
        #expect(record.planned.asTestSeconds == 1500, "planned must round-trip exactly")
        #expect(record.actual.asTestSeconds == 1800, "actual must round-trip exactly")
        #expect(record.overtime.asTestSeconds == 300, "overtime must round-trip exactly")
        // The three are distinct values on purpose: a test using equal durations cannot detect
        // two of the columns being swapped at the write site.
        #expect(record.planned != record.actual)
        withExtendedLifetime((controller, relaunchedController)) {}
    }

    /// spec §6, "Durability at graceful quit": *the final snapshot is durable before the process
    /// exits*, measured by "a quit-then-relaunch integration test asserting the last transition
    /// survived". The exit-flush tests only asserted that `flushBeforeExit()` **awaits** — nothing
    /// read its payload back, so replacing `controller.snapshot()` at the write site with any other
    /// value (an idle snapshot, say) left every test green (review 2026-08-05 round 2, F26).
    @Test("the snapshot flushed at ⌘Q is the one a relaunch reads back (spec §6)")
    func exitFlushPayloadSurvivesRelaunch() async throws {
        let container = try makeContainer()
        let store = SessionStore(container: container)
        let clock = TestClock()

        // --- session 1: a focus is running, then the Engineer quits ---
        let controller = SessionController(clock: clock)
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)

        controller.start(focusDuration: .seconds(1500), title: "ship the release")
        try await Task.sleep(for: .milliseconds(20))
        clock.advance(by: .seconds(900))        // 600 s left on the clock
        controller.tick()
        try await Task.sleep(for: .milliseconds(20))
        await coordinator.flushBeforeExit()     // ⌘Q

        // --- session 2: relaunch reads back what the flush wrote ---
        let relaunchedController = SessionController(clock: clock)
        let relaunched = SessionPersistenceCoordinator(store: store)
        relaunched.attach(to: relaunchedController)
        await relaunched.restore()

        // No time passes between quit and relaunch, so the restored state must be the flushed one
        // exactly — this is what pins the *payload*, not merely the fact that a write happened.
        guard case .focus(let remaining) = relaunchedController.state else {
            Issue.record("the flushed focus must come back as a focus, got \(relaunchedController.state)")
            return
        }
        #expect(remaining.asTestSeconds == 600,
                "the relaunch must see the focus the quit flushed, at its true remaining time")
        #expect(relaunchedController.snapshot().title == "ship the release",
                "the flushed snapshot carries the focus title")
        withExtendedLifetime((controller, relaunchedController)) {}
    }

    @Test("a focus ended early round-trips with actual < planned and no overtime")
    func earlyEndRoundTrips() async throws {
        let container = try makeContainer()
        let store = SessionStore(container: container)
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)

        controller.start(focusDuration: .seconds(1500), title: nil)
        try await Task.sleep(for: .milliseconds(20))
        clock.advance(by: .seconds(600))
        controller.tick()
        controller.endFocus()
        await coordinator.flushBeforeExit()

        let history = try await store.loadHistory()
        let record = try #require(history.sessions.first)
        #expect(record.planned.asTestSeconds == 1500)
        #expect(record.actual.asTestSeconds == 600)
        #expect(record.overtime == .zero)
        #expect(record.title == nil)
        withExtendedLifetime(controller) {}
    }
}
