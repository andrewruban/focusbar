import Testing
import Foundation
import FocusCore
import FocusData
@testable import FocusBar

/// spec §6: "Restore latency (launch → correct state visible) ≤ 500 ms with ≥ 1000 completed
/// sessions stored". test-plan.md's "## NFR validation (load)" section assigned this to T11 and it
/// was never written (review 2026-08-05, F14).
///
/// Measured scope: `restore()` against an already-open, pre-seeded 1000-record store — not
/// launch-to-first-render through the real composition root. `ModelContainer` construction and
/// migration-plan resolution (paid on the real launch path, `AppComposition.makeStoreContainer`)
/// are outside this budget and are **currently unmeasured and untracked**: a schema change that
/// makes opening a 1000-record store expensive would blow the §6 budget in production without
/// failing this test (review round 18, F161).
///
/// That is a *different* cost from `spec.md` §8's F18 item, which tracks the whole-history
/// `loadHistory` decode — that one runs inside `restore()` via `checkHistoryForDamage`, so it is
/// inside this timed window and *is* measured. Do not read F18 as covering the gap above
/// (review round 19, F163).
@MainActor
@Suite("Restore latency (spec §6)", .serialized)
struct RestoreLatencyTests {

    @Test("restore stays within 500 ms with 1000 completed sessions stored")
    func restoreLatencyAtOneThousandRecords() async throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("focusbar-latency-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let container = try makeTestContainer(at: dir.appendingPathComponent("store.sqlite"))
        let store = SessionStore(container: container)

        // Seed 1000 completed sessions plus a live snapshot to restore.
        let title = String(repeating: "s", count: 200)
        for _ in 0..<1000 {
            try await store.recordCompletedFocus(
                makeFocusSession(id: UUID(), title: title),
                advancingTo: makeSnapshot(state: .focus(remaining: .seconds(1500)))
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
