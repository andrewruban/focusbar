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
        let config = ModelConfiguration(schema: Schema(versionedSchema: SchemaV1.self), isStoredInMemoryOnly: true)
        return try ModelContainer(
            for: Schema(versionedSchema: SchemaV1.self),
            migrationPlan: SessionSchemaMigrationPlan.self,
            configurations: config
        )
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
