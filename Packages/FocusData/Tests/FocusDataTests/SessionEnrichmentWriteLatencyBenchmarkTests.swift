import Foundation
import Testing
import SwiftData
@testable import FocusData

/// spec §6: two of the three enrichment write budgets that had no measurement at all before the
/// session-flow review fix pass (review F13) — `recordTaskName` (at a full 20-entry history, the
/// worst-case eviction/dedup path, AC-04) and `attachNote` (at the 200-character note bound,
/// AC-12). Mirrors `StorageBudgetTests.writeLatencyThroughThePort`'s shape: measured through the
/// real actor-isolated store, over a REAL on-disk container (review round 2, R2-F13 — the original
/// version of this file used `makeTestStoreContainer()`, an IN-MEMORY container, which never
/// exercises SQLite's actual write path; an in-memory write always looks fast regardless of what
/// the real disk I/O costs, defeating the point of a latency budget. `Support/Builders.swift`'s own
/// doc on `makeStoreContainer(at:)` names this exact defect class — "for the cases where in-memory
/// would measure the wrong thing (storage growth, write latency; review round 21, F174)" — a prior
/// round already fixed it for a DIFFERENT test; this file had silently reintroduced it).
@Suite("SessionEnrichmentStore write-latency benchmarks (spec §6)", .serialized)
struct SessionEnrichmentWriteLatencyBenchmarkTests {

    /// Mirrors `StorageBudgetTests.makeOnDiskStore()` — a real on-disk container in a temp
    /// directory, not shared with that suite's own directories.
    private func makeOnDiskStore() throws -> (SessionEnrichmentStore, URL) {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("focusbar-enrichment-latency-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let container = try makeStoreContainer(at: dir.appendingPathComponent("store.sqlite"))
        return (SessionEnrichmentStore(container: container), dir)
    }

    @Test("recordTaskName meets the ≤ 50 ms budget at a full 20-entry history, through a real on-disk store (p95, 100 iterations)")
    func recordTaskNameLatencyAtFullHistory() async throws {
        let (store, dir) = try makeOnDiskStore()
        defer { try? FileManager.default.removeItem(at: dir) }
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
        print("SessionEnrichmentStore.recordTaskName (on-disk): p50=\(samples[samples.count / 2])ms p95=\(p95)ms (budget: ≤50ms)")
        #expect(p95 <= 50, "spec §6 budgets ≤ 50 ms per recent-task history write; measured p95 \(p95) ms")
    }

    @Test("attachNote meets the ≤ 50 ms budget at the 200-character note bound, through a real on-disk store (p95, 100 iterations)")
    func attachNoteLatencyAt200Characters() async throws {
        let (store, dir) = try makeOnDiskStore()
        defer { try? FileManager.default.removeItem(at: dir) }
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
        print("SessionEnrichmentStore.attachNote (on-disk): p50=\(samples[samples.count / 2])ms p95=\(p95)ms (budget: ≤50ms)")
        #expect(p95 <= 50, "spec §6 budgets ≤ 50 ms per note-attach write; measured p95 \(p95) ms")
    }
}
