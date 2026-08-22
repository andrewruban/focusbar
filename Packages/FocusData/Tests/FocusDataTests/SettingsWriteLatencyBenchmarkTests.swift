import Foundation
import Testing
import SwiftData
import FocusCore
@testable import FocusData

/// T15 (spec §6): settings save and load must each meet the same ≤ 50 ms (p95) budget as the
/// session write path, over ≥ 100 iterations — through `SettingsStore` itself, not a raw
/// `ModelContext` (the same "guard the port, not the primitive" lesson `WriteLatencyBenchmarkTests`
/// documents, review F14).
@Suite("Settings write/load latency (spec §6)")
struct SettingsWriteLatencyBenchmarkTests {

    private func makeSettings(_ i: Int) -> AppSettings {
        AppSettings(
            focusDuration: .seconds(1500 + Double(i)), shortBreakDuration: .seconds(300),
            longBreakDuration: .seconds(900), focusesBeforeLongBreak: 4,
            overtimeEnabled: true, autoStartEnabled: false
        )
    }

    @Test("saveSettings meets the ≤ 50 ms budget (p95, 100 iterations)")
    func saveLatency() async throws {
        let store = SettingsStore(container: try makeTestStoreContainer())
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
        let store = SettingsStore(container: try makeTestStoreContainer())
        try await store.saveSettings(makeSettings(0))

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
