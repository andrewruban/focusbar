import Foundation
import Testing
import SwiftData
@testable import FocusData

/// app-chrome-settings spec §6 "Reset duration": `removeAllLocalData()` on an on-disk store of
/// 10 000 sessions, 10 000 notes and 500 recent task names completes in ≤ 2 s at the 95th
/// percentile — through `LocalDataStore` itself, against a REAL on-disk store, one unmeasured
/// warm-up then 20 measured iterations, each on a fresh copy of the seeded store (a removal leaves
/// nothing to remove twice). The store is seeded ONCE into a template directory and copied file by
/// file per iteration: seeding 20 500 rows through SwiftData 21 times cost ~28 s of a gate whose
/// whole package suite otherwise runs in seconds, and the copy is not inside the timed span.
/// `.serialized` because disk benchmarks run against each other measure contention, not the
/// budget. A figure from a developer machine is reported as such; the row is closed by the CI
/// runner's run (spec §6 footnote).
@Suite("Local data removal duration (app-chrome-settings spec §6)", .serialized)
struct LocalDataRemovalBenchmarkTests {

    @Test("removeAllLocalData meets the ≤ 2 s budget (p95, 20 measured iterations after one warm-up)")
    func removalLatency() async throws {
        let iterations = 20
        let root = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("focusbar-reset-bench-\(UUID().uuidString)", isDirectory: true)
        let template = root.appendingPathComponent("template", isDirectory: true)
        try FileManager.default.createDirectory(at: template, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        // Seed in a nested scope so the seeding container is released before its files are
        // copied; the copy takes every file in the directory (the sqlite file and its WAL/SHM
        // siblings), so whatever the WAL still holds travels with it.
        try {
            let seedContainer = try makeStoreContainer(at: template.appendingPathComponent("store.sqlite"))
            try seedEveryKind(seedContainer, sessions: 10_000, notes: 10_000, recentTasks: 500)
        }()
        let templateFiles = try FileManager.default.contentsOfDirectory(atPath: template.path)

        var samples: [Double] = []
        for i in 0...iterations {
            let dir = root.appendingPathComponent("run-\(i)", isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            for name in templateFiles {
                try FileManager.default.copyItem(at: template.appendingPathComponent(name), to: dir.appendingPathComponent(name))
            }
            let store = LocalDataStore(container: try makeStoreContainer(at: dir.appendingPathComponent("store.sqlite")))

            // Sanity, outside the timed span: the copy really carries the seeded rows. Without
            // this an empty copy would pass the budget below while removing nothing.
            #expect(try await store.localDataCounts() == LocalDataCounts(sessions: 10_000, notes: 10_000, recentTaskNames: 500))

            let start = DispatchTime.now()
            try await store.removeAllLocalData()
            let end = DispatchTime.now()
            if i > 0 { samples.append(Double(end.uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000) }

            // Sanity, outside the timed span: the removal really emptied the store.
            #expect(try await store.localDataCounts() == LocalDataCounts(sessions: 0, notes: 0, recentTaskNames: 0))
        }
        samples.sort()
        let p95 = samples[Int((Double(samples.count) * 0.95).rounded(.up)) - 1]
        print("BENCH reset-removal p95_ms=\(String(format: "%.1f", p95)) max_ms=\(String(format: "%.1f", samples.last!)) n=\(samples.count)")
        #expect(p95 <= 2000, "reset removal p95 \(p95) ms exceeds the 2 s budget")
    }
}
