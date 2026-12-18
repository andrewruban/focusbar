import Foundation
import Testing
import SwiftData
@testable import FocusData

/// AC-16 / spec §6: saving the worklog preference must meet the same ≤ 50 ms (p95) budget as the
/// other write paths — through `WorklogStore` itself, not a raw `ModelContext` (the "guard the
/// port, not the primitive" lesson `SettingsWriteLatencyBenchmarkTests` documents), and against a
/// REAL on-disk store, since an in-memory container measures the wrong thing (see
/// `makeStoreContainer(at:)`). `.serialized` for the same reason as the settings benchmark: disk
/// benchmarks run against each other measure contention, not the budget.
@Suite("Worklog preference write latency (spec §6)", .serialized)
struct WorklogPreferenceWriteLatencyBenchmarkTests {

    @Test("saveOvertimeCountsAsFocus meets the ≤ 50 ms budget (p95, 100 measured iterations after one warm-up)")
    func saveLatency() async throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("focusbar-worklog-latency-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = WorklogStore(container: try makeStoreContainer(at: dir.appendingPathComponent("store.sqlite")))

        // Unmeasured warm-up: the first save pays for creating the row and the first sqlite
        // transaction, which is not the steady-state write the budget is about. It writes `true`
        // so that the sanity check below — which expects the loop's last value, `false` — cannot
        // be satisfied by the warm-up alone.
        try await store.saveOvertimeCountsAsFocus(true)

        let iterations = 100
        var samples: [Double] = []
        samples.reserveCapacity(iterations)
        for i in 0..<iterations {
            let start = DispatchTime.now()
            try await store.saveOvertimeCountsAsFocus(i % 2 == 0)
            let end = DispatchTime.now()
            samples.append(Double(end.uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000)
        }

        // Sanity, once, outside the timed loop: the last save (i == 99) wrote false, the opposite
        // of the warm-up. Without this a save that did nothing would pass the budget below while
        // measuring nothing.
        #expect(try await store.loadOvertimeCountsAsFocus() == false, "sanity: the timed saves must actually have been written")

        samples.sort()
        let p50 = samples[samples.count / 2]
        let p95 = samples[Int(Double(samples.count) * 0.95)]
        print("WorklogStore.saveOvertimeCountsAsFocus: p50=\(p50)ms p95=\(p95)ms (budget: ≤50ms)")
        #expect(p95 <= 50.0, "p95 worklog preference save latency \(p95)ms exceeds the spec §6 budget of 50ms")
    }
}
