import Foundation
import Testing
import SwiftData
@testable import FocusData

/// T3 (sad.md §11's top risk): the ≤ 50 ms write budget (spec §6) was chosen for
/// transactionality (ADR-0002), not measured for speed. This is the original T3 spike number,
/// kept as the floor measurement of what SwiftData itself costs.
///
/// It times a raw `ModelContext`, NOT the port, so it does not guard `SessionStore`'s actual write
/// path — it passed regardless of what the store did (review 2026-08-05, F14). The budget that
/// actually guards spec §6 is `StorageBudgetTests.writeLatencyThroughThePort`; this one stays only
/// as the SwiftData baseline the spike established.
@Suite("Write-latency benchmark")
struct WriteLatencyBenchmarkTests {

    @Test("combined append-and-advance write meets the ≤ 50 ms budget (p95, 100 iterations)")
    func combinedWriteLatency() throws {
        let config = ModelConfiguration(schema: Schema(versionedSchema: SchemaV1.self), isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: Schema(versionedSchema: SchemaV1.self),
            migrationPlan: SessionSchemaMigrationPlan.self,
            configurations: config
        )
        let context = ModelContext(container)

        // Seed the singleton snapshot row once, as a real run would after the first transition.
        let snapshotRow = StoredLiveSnapshot(schemaVersion: 1, snapshotData: Data("seed".utf8))
        context.insert(snapshotRow)
        try context.save()

        var samples: [Double] = []
        samples.reserveCapacity(100)

        for i in 0..<100 {
            let start = DispatchTime.now()

            let record = StoredFocusSession(
                id: UUID(),
                plannedSeconds: 1500,
                actualSeconds: 1500,
                overtimeSeconds: 0,
                title: "deep-work block",
                completedAt: Date(timeIntervalSince1970: 1_700_000_000 + Double(i))
            )
            context.insert(record)
            snapshotRow.snapshotData = Data("iteration-\(i)".utf8)
            try context.save()

            let end = DispatchTime.now()
            let ms = Double(end.uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000
            samples.append(ms)
        }

        samples.sort()
        let p50 = samples[samples.count / 2]
        let p95 = samples[Int(Double(samples.count) * 0.95)]

        // Recorded back into sad.md §11 and the epic's Hard Rules by this task's DoD.
        print("WriteLatencyBenchmark: p50=\(p50)ms p95=\(p95)ms (budget: ≤50ms)")

        #expect(p95 <= 50.0, "p95 write latency \(p95)ms exceeds the spec §6 budget of 50ms — see T3's go/no-go note")
    }
}
