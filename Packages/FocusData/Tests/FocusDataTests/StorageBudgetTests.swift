import Foundation
import Testing
import SwiftData
import FocusCore
@testable import FocusData

/// spec §6 budgets that had no measurement at all before review 2026-08-05 (F14):
/// per-record storage growth, and the write-latency budget measured through the actual port.
/// `.serialized` because both cases write thousands of records to a real sqlite file — running
/// them against each other measures disk contention rather than the budget. It is **not** what
/// fixed F29's intermittent SIGSEGV: that is `--no-parallel` in the Makefile's `test-packages`
/// target (measured 0 crashes / 25 runs, against 2 / 25 for the `Builders.swift` lock, which cannot
/// reach the store load). Do not drop `--no-parallel` on the strength of this attribute or that
/// lock.
@Suite("Storage budgets (spec §6)", .serialized)
struct StorageBudgetTests {

    /// A real on-disk container in a temp directory — per-record growth is meaningless in memory.
    private func makeOnDiskStore() throws -> (SessionStore, URL) {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("focusbar-budget-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let container = try makeStoreContainer(at: dir.appendingPathComponent("store.sqlite"))
        return (SessionStore(container: container), dir)
    }

    // The temp directory is still not deleted, but for a narrower reason than the note this
    // replaces claimed: SwiftData keeps writing through a background queue after the last `await`
    // returns, so tearing the store file out from under a live `ModelContainer` is its own hazard —
    // unrelated to F29's crash, and not worth reintroducing to reclaim ~1 MB that
    // `NSTemporaryDirectory()` reclaims anyway.

    /// Size of the durable store file only. The -wal / -shm companions are transient journal
    /// state that SQLite checkpoints away; charging retained per-record cost for them would
    /// measure write amplification, not storage growth.
    private func storeFileSize(_ dir: URL) -> Int {
        let url = dir.appendingPathComponent("store.sqlite")
        return (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
    }

    private func directorySize(_ dir: URL) -> Int {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return files.reduce(0) { total, file in
            total + ((try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
    }

    /// Measured as MARGINAL growth: SQLite preallocates pages and carries a WAL, so dividing the
    /// whole file by a small record count charges every record for fixed overhead (~17 KB/record
    /// at n=200). Filling a warm store and measuring the delta over the next batch is what "per-
    /// record storage growth" in spec §6 actually means.
    @Test("a completed session costs ≤ 2 KB on disk at the 200-character title bound (spec §6)")
    func perRecordStorageGrowth() async throws {
        let (store, dir) = try makeOnDiskStore()
        let title = String(repeating: "t", count: 200)   // the spec's stated bound

        // Warm-up: absorb the fixed page/WAL overhead.
        for _ in 0..<500 {
            try await store.recordCompletedFocus(makeFocusSession(id: UUID(), title: title),
                                                 advancingTo: makeSnapshot())
        }
        let baseline = storeFileSize(dir)

        let measured = 1000
        for _ in 0..<measured {
            try await store.recordCompletedFocus(makeFocusSession(id: UUID(), title: title),
                                                 advancingTo: makeSnapshot())
        }
        let perRecord = Double(storeFileSize(dir) - baseline) / Double(measured)
        let perRecordIncludingJournal = Double(directorySize(dir) - baseline) / Double(measured)
        print("per-record: \(Int(perRecord)) bytes retained, \(Int(perRecordIncludingJournal)) bytes including journal")

        #expect(try await store.loadHistory().sessions.count == 1500)
        #expect(perRecord <= 2048,
                "spec §6 budgets ≤ 2 KB per completed session at a 200-char title; measured \(Int(perRecord)) bytes")
    }

    /// The existing benchmark timed a raw ModelContext, so it did not guard the port's real write
    /// path at all — it passed at p95 = 0.30 ms regardless of what SessionStore did (F14).
    @Test("the combined write meets the ≤ 50 ms budget through SessionStore itself (spec §6)")
    func writeLatencyThroughThePort() async throws {
        let (store, _) = try makeOnDiskStore()

        var samples: [Double] = []
        for _ in 0..<100 {
            let start = Date()
            try await store.recordCompletedFocus(makeFocusSession(id: UUID()), advancingTo: makeSnapshot())
            samples.append(Date().timeIntervalSince(start) * 1000)
        }
        samples.sort()
        let p95 = samples[Int(Double(samples.count) * 0.95)]
        print("SessionStore.recordCompletedFocus: p50=\(samples[samples.count / 2])ms p95=\(p95)ms (budget: ≤50ms)")
        #expect(p95 <= 50, "spec §6 budgets ≤ 50 ms per transition write; measured p95 \(p95) ms")
    }
}
