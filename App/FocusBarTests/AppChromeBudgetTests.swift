import Testing
import Foundation
import SwiftData
import FocusCore
import FocusData
@testable import FocusBar

/// app-chrome-settings spec §6 "Reset duration": the whole reset — `LocalDataReset.confirm()`, from
/// the confirmation to the outcome: the drains, the removal, the re-seed of every first-launch owner
/// and the return to idle — on an on-disk store of 10 000 sessions, 10 000 notes and 500 recent task
/// names, ≤ 2 s at the 95th percentile, one unmeasured warm-up then 20 measured iterations.
///
/// `LocalDataRemovalBenchmarkTests` (FocusData) measures the removal alone; this measures what the
/// Engineer waits for. The store is seeded once into a template directory and copied per iteration,
/// for the reason that benchmark gives; the copy, the opening and the launch restore are outside the
/// timed span. A figure from a developer machine is reported as such; the row is closed by the CI
/// runner's run (spec §6 footnote).
@MainActor
@Suite(.serialized) struct AppChromeBudgetTests {

    static let sessions = 10_000
    static let notes = 10_000
    static let recentTasks = 500

    @Test("a reset meets the ≤ 2 s budget (p95, 20 measured iterations after one warm-up)")
    func resetLatency() async throws {
        let iterations = 20
        let root = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("focusbar-app-reset-bench-\(UUID().uuidString)", isDirectory: true)
        let template = root.appendingPathComponent("template", isDirectory: true)
        try FileManager.default.createDirectory(at: template, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        // Seeded in its own scope so the seeding container is released before its files are copied;
        // every file in the directory is copied, so whatever the WAL still holds travels with it.
        try {
            let seeding = try AppComposition.makeStoreContainer(url: template.appendingPathComponent("store.sqlite"))
            try Self.seed(seeding.container)
        }()
        let templateFiles = try FileManager.default.contentsOfDirectory(atPath: template.path)

        var samples: [Double] = []
        for i in 0...iterations {
            let dir = root.appendingPathComponent("run-\(i)", isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            for name in templateFiles {
                try FileManager.default.copyItem(at: template.appendingPathComponent(name), to: dir.appendingPathComponent(name))
            }
            let app = try await AppChromeFlowTests.Launch(dir: dir)
            defer { app.preferences.discard() }

            // Sanity, outside the timed span: the copy carries the seeded rows. An empty copy would
            // pass the budget while removing nothing.
            #expect(await app.wiring.localDataReset.request() == .confirm(LocalDataCounts(
                sessions: Self.sessions, notes: Self.notes, recentTaskNames: Self.recentTasks)))

            let start = DispatchTime.now()
            let outcome = await app.wiring.localDataReset.confirm()
            let end = DispatchTime.now()
            if i > 0 { samples.append(Double(end.uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000) }

            #expect(outcome == .done)
            #expect(try await app.stores.localData.localDataCounts() == LocalDataCounts(sessions: 0, notes: 0, recentTaskNames: 0))
        }
        samples.sort()
        let p95 = samples[Int((Double(samples.count) * 0.95).rounded(.up)) - 1]
        print("BENCH app-reset p95_ms=\(String(format: "%.1f", p95)) max_ms=\(String(format: "%.1f", samples.last!)) n=\(samples.count)")
        #expect(p95 <= 2000, "reset p95 \(p95) ms exceeds the 2 s budget")
    }

    static func seed(_ container: ModelContainer) throws {
        let context = ModelContext(container)
        let base = Date(timeIntervalSince1970: 1_800_000_000)
        for i in 0..<sessions {
            let id = UUID()
            context.insert(StoredFocusSession(
                id: id, plannedSeconds: 1500, actualSeconds: 1500, overtimeSeconds: 0,
                title: "task \(i % recentTasks)", completedAt: base.addingTimeInterval(Double(i) * 1800)))
            if i < notes { context.insert(StoredSessionNote(id: id, noteText: "note \(i)")) }
        }
        for i in 0..<recentTasks {
            context.insert(StoredRecentTask(name: "task \(i)", lastUsedAt: base.addingTimeInterval(Double(i))))
        }
        try context.save()
    }
}
