import Testing
import Foundation
import SwiftData
import FocusCore
import FocusData
@testable import FocusBar

/// spec §6: "Restore latency (launch → correct state visible) ≤ 500 ms with ≥ 1000 completed
/// sessions stored", measured by a "launch-to-first-render timing test, seeded with 1000 records".
/// test-plan.md:73-75 assigned this to T11 and it was never written (review 2026-08-05, F14).
@MainActor
@Suite("Restore latency (spec §6)", .serialized)
struct RestoreLatencyTests {

    @Test("restore stays within 500 ms with 1000 completed sessions stored")
    func restoreLatencyAtOneThousandRecords() async throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("focusbar-latency-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let config = ModelConfiguration(
            schema: Schema(versionedSchema: SchemaV1.self),
            url: dir.appendingPathComponent("store.sqlite")
        )
        let container = try ModelContainer(
            for: Schema(versionedSchema: SchemaV1.self),
            migrationPlan: SessionSchemaMigrationPlan.self,
            configurations: config
        )
        let store = SessionStore(container: container)

        // Seed 1000 completed sessions plus a live snapshot to restore.
        let title = String(repeating: "s", count: 200)
        for _ in 0..<1000 {
            try await store.recordCompletedFocus(
                makeFocusSession(id: UUID(), title: title),
                advancingTo: makeAppSnapshot(state: .focus(remaining: .seconds(1500)))
            )
        }

        let clock = TestClock()
        let controller = SessionController(clock: clock)
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)

        let start = Date()
        await coordinator.restore()
        let elapsedMs = Date().timeIntervalSince(start) * 1000

        print("restore with 1000 stored records: \(Int(elapsedMs)) ms (budget: ≤500 ms)")
        #expect(elapsedMs <= 500,
                "spec §6 budgets ≤500 ms to restore with ≥1000 records; measured \(Int(elapsedMs)) ms")
        withExtendedLifetime(controller) {}
    }
}
