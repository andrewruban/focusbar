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
    /// Returns the directory too so the caller can remove it once done (review round 11, R11-9):
    /// this helper's own return happens before the caller's measurements run, so a `defer` in here
    /// would delete the directory out from under the store it just built.
    private func makeOnDiskStore() throws -> (SessionStore, URL) {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("focusbar-budget-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let container = try makeStoreContainer(at: dir.appendingPathComponent("store.sqlite"))
        return (SessionStore(container: container), dir)
    }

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
    @Test("a completed session costs ≤ 2 KB on disk at the 200-character title AND a 200-character note (spec §6)")
    func perRecordStorageGrowth() async throws {
        let (store, dir) = try makeOnDiskStore()
        defer { try? FileManager.default.removeItem(at: dir) } // review round 11, R11-9
        let title = String(repeating: "t", count: 200)   // the spec's stated bound
        let note = String(repeating: "n", count: 200)    // review F13: the note lives in its own
                                                          // StoredSessionNote row — the title-only
                                                          // measurement this test used to take did
                                                          // not cover it.
        // A second container at the SAME url (SwiftData tolerates more than one over one file,
        // per `AppComposition.makeStores`'s own doc) — `makeOnDiskStore()` returns only the
        // `SessionStore` side.
        let enrichmentStore = SessionEnrichmentStore(container: try makeStoreContainer(at: dir.appendingPathComponent("store.sqlite")))

        // Warm-up: absorb the fixed page/WAL overhead — each session also carries a note, matching
        // the measured batch below, so the baseline already reflects both tables' fixed cost.
        for _ in 0..<500 {
            let id = UUID()
            try await store.recordCompletedFocus(makeFocusSession(id: id, title: title), advancingTo: makeSnapshot())
            try await enrichmentStore.attachNote(note, to: id)
        }
        let baseline = storeFileSize(dir)

        let measured = 1000
        for _ in 0..<measured {
            let id = UUID()
            try await store.recordCompletedFocus(makeFocusSession(id: id, title: title), advancingTo: makeSnapshot())
            try await enrichmentStore.attachNote(note, to: id)
        }
        let perRecord = Double(storeFileSize(dir) - baseline) / Double(measured)
        let perRecordIncludingJournal = Double(directorySize(dir) - baseline) / Double(measured)
        print("per-record (session + 200-char note): \(Int(perRecord)) bytes retained, \(Int(perRecordIncludingJournal)) bytes including journal")

        #expect(try await store.loadHistory().sessions.count == 1500)
        // review round 2, R2-F14: without this, a silently no-op `attachNote` (the 1500 note writes
        // landing nowhere) would make `perRecord` measure SMALLER, not larger — this test would
        // then pass MORE easily on exactly the defect it exists to catch. Fetched through a fresh
        // `ModelContext` over the same on-disk container, not through `SessionEnrichmentStoring`
        // (which has no row-count accessor) — `StoredSessionNote` is `public`, so the test target
        // can reach it directly.
        let verificationContext = ModelContext(try makeStoreContainer(at: dir.appendingPathComponent("store.sqlite")))
        let noteCount = try verificationContext.fetchCount(FetchDescriptor<StoredSessionNote>())
        #expect(noteCount == 1500, "sanity: every attachNote call above must have actually landed a StoredSessionNote row — a silent no-op would make the measured per-record figure understate the real cost")
        // review round 3, T-F14: the count alone does not prove the row holds the FULL 200-char
        // payload — an `attachNote` that silently truncated or stored an empty string would still
        // create 1500 rows, understating `perRecord` in a different way than a missing row does.
        let storedNotes = try verificationContext.fetch(FetchDescriptor<StoredSessionNote>())
        #expect(
            storedNotes.allSatisfy { $0.noteText?.count == 200 },
            "every stored note must hold the full 200-character payload this measurement claims to include"
        )
        // WHICH figure the budget governs (review round 5, R5-F11). `perRecord` is the retained
        // `.sqlite` growth; `perRecordIncludingJournal` above adds the transient WAL/journal, which
        // SQLite sizes by write-batch behaviour rather than row content and checkpoints away. Only
        // the retained figure is budgeted, and spec §6 now says so in the row itself — worth pinning
        // here too, because this feature's new `StoredSessionNote` row pushed the journal-inclusive
        // number past 2 KB (≈2,331 B) while the budgeted one is ≈811 B. A reader seeing both printed
        // must not have to guess which one the assertion below is about.
        #expect(perRecord <= 2048,
                "spec §6 budgets ≤ 2 KB of RETAINED .sqlite growth per completed session incl. its note at a 200-char title/note (the journal-inclusive figure is deliberately not budgeted — see spec §6); measured \(Int(perRecord)) bytes retained")
    }

    /// The existing benchmark timed a raw ModelContext, so it did not guard the port's real write
    /// path at all — it passed at p95 = 0.30 ms regardless of what SessionStore did (F14).
    @Test("the combined write meets the ≤ 50 ms budget through SessionStore itself (spec §6)")
    func writeLatencyThroughThePort() async throws {
        let (store, dir) = try makeOnDiskStore()
        defer { try? FileManager.default.removeItem(at: dir) } // review round 11, R11-9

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
