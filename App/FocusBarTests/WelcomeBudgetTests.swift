import Testing
import Foundation
import FocusCore
import FocusData
@testable import FocusBar

/// first-run-onboarding spec §6 / SAD §10 — the two launch budgets, through `completeLaunchWiring`
/// over an on-disk store:
///
/// - "Welcome shown": from the launch restore returning to the welcome window showing — where the
///   production window becomes key — ≤ 1 s;
/// - "Work added to a launch": on a launch that is not a first launch, the decision not to show the
///   welcome — the presenter's whole offer, with its store read on the store's actor — ≤ 20 ms at
///   the 95th percentile, one warm-up then 20 measured iterations, on a store holding a session.
///
/// A figure from a developer machine is reported as such; each row is closed by the CI runner's run.
@MainActor
@Suite(.serialized) struct WelcomeBudgetTests {

    @Test("a first launch shows the welcome within 1 s of the launch restore returning")
    func welcomeShownBudget() async throws {
        let dir = try WelcomeCompositionTests.tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let launch = try await WelcomeCompositionTests.Launch(dir: dir)
        defer { launch.tearDown() }

        #expect(await launch.offered)
        let restored = try #require(launch.restoreReturned.at)
        let shown = try #require(launch.windows.last?.shownAt)
        let ms = Self.milliseconds(shown - restored)
        print("BENCH welcome-shown ms=\(String(format: "%.2f", ms)) budget_ms=1000")
        #expect(ms >= 0, "shown after the restore returned")
        #expect(ms < 1000, "welcome shown \(ms) ms after the restore exceeds the 1 s budget")
    }

    @Test("on a launch that is not a first launch, deciding not to show the welcome meets ≤ 20 ms p95")
    func decisionBudget() async throws {
        let iterations = 20
        let dir = try WelcomeCompositionTests.tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try await WelcomeCompositionTests.seedASession(in: dir)
        let launch = try await WelcomeCompositionTests.Launch(dir: dir)
        defer { launch.tearDown() }
        #expect(await launch.offered == false, "sanity: the launch's own offer decided not to show")
        // Sanity: what decides is the store read — an unreachable store would also show nothing,
        // without reading anything, and pass the budget for the wrong reason.
        #expect(await launch.presenter.gatherFacts().storedData == .holdsARecord)

        var samples: [Double] = []
        for i in 0...iterations {
            let start = ContinuousClock.now
            let showed = await launch.presenter.offerAtLaunch()
            let elapsed = ContinuousClock.now - start
            #expect(!showed)
            if i > 0 { samples.append(Self.milliseconds(elapsed)) }
        }
        #expect(launch.windows.windows.isEmpty)
        samples.sort()
        let p95 = samples[Int((Double(samples.count) * 0.95).rounded(.up)) - 1]
        print("BENCH welcome-decision p95_ms=\(String(format: "%.2f", p95)) max_ms=\(String(format: "%.2f", samples.last!)) n=\(samples.count)")
        #expect(p95 <= 20, "decision p95 \(p95) ms exceeds the 20 ms budget")
    }

    static func milliseconds(_ duration: Duration) -> Double {
        Double(duration.components.seconds) * 1000 + Double(duration.components.attoseconds) / 1e15
    }
}
