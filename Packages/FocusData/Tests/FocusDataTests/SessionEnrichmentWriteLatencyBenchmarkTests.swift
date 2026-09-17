import Foundation
import Testing
import SwiftData
@testable import FocusData

/// spec §6: two of the three enrichment write budgets that had no measurement at all before the
/// session-flow review fix pass (review F13) — `recordTaskName` (at a full 20-entry history, the
/// worst-case eviction/dedup path, AC-04) and `attachNote` (at the 200-character note bound,
/// AC-12). Mirrors `StorageBudgetTests.writeLatencyThroughThePort`'s shape: measured through the
/// real actor-isolated store, not a raw `ModelContext`.
@Suite("SessionEnrichmentStore write-latency benchmarks (spec §6)")
struct SessionEnrichmentWriteLatencyBenchmarkTests {

    @Test("recordTaskName meets the ≤ 50 ms budget at a full 20-entry history (p95, 100 iterations)")
    func recordTaskNameLatencyAtFullHistory() async throws {
        let store = SessionEnrichmentStore(container: try makeTestStoreContainer())
        for i in 1...20 {
            try await store.recordTaskName("seed-\(i)")
        }

        var samples: [Double] = []
        samples.reserveCapacity(100)
        for i in 0..<100 {
            let start = DispatchTime.now()
            try await store.recordTaskName("iteration-\(i)")
            let end = DispatchTime.now()
            samples.append(Double(end.uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000)
        }
        samples.sort()
        let p95 = samples[Int(Double(samples.count) * 0.95)]
        print("SessionEnrichmentStore.recordTaskName: p50=\(samples[samples.count / 2])ms p95=\(p95)ms (budget: ≤50ms)")
        #expect(p95 <= 50, "spec §6 budgets ≤ 50 ms per recent-task history write; measured p95 \(p95) ms")
    }

    @Test("attachNote meets the ≤ 50 ms budget at the 200-character note bound (p95, 100 iterations)")
    func attachNoteLatencyAt200Characters() async throws {
        let store = SessionEnrichmentStore(container: try makeTestStoreContainer())
        let note = String(repeating: "n", count: 200)

        var samples: [Double] = []
        samples.reserveCapacity(100)
        for _ in 0..<100 {
            let start = DispatchTime.now()
            try await store.attachNote(note, to: UUID())
            let end = DispatchTime.now()
            samples.append(Double(end.uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000)
        }
        samples.sort()
        let p95 = samples[Int(Double(samples.count) * 0.95)]
        print("SessionEnrichmentStore.attachNote: p50=\(samples[samples.count / 2])ms p95=\(p95)ms (budget: ≤50ms)")
        #expect(p95 <= 50, "spec §6 budgets ≤ 50 ms per note-attach write; measured p95 \(p95) ms")
    }
}
