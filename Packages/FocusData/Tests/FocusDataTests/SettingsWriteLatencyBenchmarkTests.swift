import Foundation
import Testing
import SwiftData
import FocusCore
@testable import FocusData

/// T15 (spec §6): settings save and load must each meet the same ≤ 50 ms (p95) budget as the
/// session write path, over ≥ 100 iterations — through `SettingsStore` itself, not a raw
/// `ModelContext` (the same "guard the port, not the primitive" lesson `WriteLatencyBenchmarkTests`
/// documents, review F14), and against a REAL on-disk store, matching spec §6's own wording
/// ("same harness as the Month 2 write benchmark") and `test-plan.md` — an in-memory container
/// measures the wrong thing here exactly as `Builders.swift`'s `makeStoreContainer(at:)` doc
/// comment already warns for write latency (review round 21, F174; this suite missed that lesson
/// on its own first pass — review round 2, G6).
/// `.serialized`, same reasoning as `StorageBudgetTests`: both cases write to a real sqlite file,
/// and running disk-based benchmarks against each other measures contention, not the budget.
@Suite("Settings write/load latency (spec §6)", .serialized)
struct SettingsWriteLatencyBenchmarkTests {

    private func makeSettings(_ i: Int) -> AppSettings {
        AppSettings(
            focusDuration: .seconds(1500 + Double(i)), shortBreakDuration: .seconds(300),
            longBreakDuration: .seconds(900), focusesBeforeLongBreak: 4,
            overtimeEnabled: true, autoStartEnabled: false
        )
    }

    /// A real on-disk container in a temp directory, mirroring `StorageBudgetTests.makeOnDiskStore`
    /// — write/read latency against an in-memory container measures the wrong thing. Returns the
    /// directory too (review round 10, R10 minors — E1) so the caller can remove it once done —
    /// this helper's own return happens before the caller's work, so a `defer` in here would
    /// delete the directory out from under the store it just built.
    private func makeOnDiskStore() throws -> (store: SettingsStore, dir: URL) {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("focusbar-settings-latency-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let container = try makeStoreContainer(at: dir.appendingPathComponent("store.sqlite"))
        return (SettingsStore(container: container), dir)
    }

    @Test("saveSettings meets the ≤ 50 ms budget (p95, 100 iterations)")
    func saveLatency() async throws {
        let (store, dir) = try makeOnDiskStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        var samples: [Double] = []
        samples.reserveCapacity(100)

        for i in 0..<100 {
            let start = DispatchTime.now()
            try await store.saveSettings(makeSettings(i))
            let end = DispatchTime.now()
            samples.append(Double(end.uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000)
        }

        samples.sort()
        let p50 = samples[samples.count / 2]
        let p95 = samples[Int(Double(samples.count) * 0.95)]
        print("SettingsStore.saveSettings: p50=\(p50)ms p95=\(p95)ms (budget: ≤50ms)")
        #expect(p95 <= 50.0, "p95 settings save latency \(p95)ms exceeds the spec §6 budget of 50ms")
    }

    @Test("loadSettings meets the ≤ 50 ms budget (p95, 100 iterations)")
    func loadLatency() async throws {
        let (store, dir) = try makeOnDiskStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        try await store.saveSettings(makeSettings(0))

        // Sanity, once, outside the timed loop (review round 17, stage-2): a degenerate load path
        // returning `nil` immediately would still pass the p95 budget below while measuring
        // nothing — "guard the port, not the primitive" applies to the RESULT, not only the timing.
        #expect(try await store.loadSettings() != nil, "sanity: the row saved above must actually be readable, or every sample below is timing a no-op")

        var samples: [Double] = []
        samples.reserveCapacity(100)

        for _ in 0..<100 {
            let start = DispatchTime.now()
            _ = try await store.loadSettings()
            let end = DispatchTime.now()
            samples.append(Double(end.uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000)
        }

        samples.sort()
        let p50 = samples[samples.count / 2]
        let p95 = samples[Int(Double(samples.count) * 0.95)]
        print("SettingsStore.loadSettings: p50=\(p50)ms p95=\(p95)ms (budget: ≤50ms)")
        #expect(p95 <= 50.0, "p95 settings load latency \(p95)ms exceeds the spec §6 budget of 50ms")
    }
}
