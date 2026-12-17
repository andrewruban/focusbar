import Testing
import Foundation
import Observation
import SwiftData
import FocusCore
import FocusData
@testable import FocusBar

/// today-worklog T14, spec §6 budgets (test-plan.md "NFR validation (load)"): the Today view ready
/// within 100 ms, the copy within 100 ms and the preference write within 50 ms, each as p95.
///
/// Convention (spec §6, "How the latency rows are measured"; `RestoreLatencyTests`,
/// `WorklogPreferenceWriteLatencyBenchmarkTests`): an ON-DISK store in a temporary directory removed
/// afterwards, one unmeasured warm-up iteration, then p95 over at least 20 measured iterations,
/// `.serialized` so disk benchmarks do not measure each other. The store holds 1 500 completed
/// focus sessions on the shipped schema, 50 inside today's local-day window (about half with a
/// note), the rest on earlier days.
///
/// What each measurement INCLUDES, so the number can be read honestly:
/// - Today ready: from the call of `TodayModel.show()` to the moment `state` is `.loaded` with the
///   day's 50 lines, observed through `withObservationTracking` (no polling interval in the number).
///   It covers the real coordinator, the real `WorklogStore` fetch on disk, the preference read and
///   the aggregation. It does not cover SwiftUI rendering.
/// - Copy: from the call of `TodayModel.copy()` to its return, which is after the day was re-read
///   and the pasteboard double accepted the text (the confirmation timer is spawned, not awaited).
/// - Setting write: one `SessionPersistenceCoordinator.saveOvertimeCountsAsFocus` call, alternating
///   values so every iteration really writes.
///
/// NAMED RESIDUALS:
/// - R-HOST: a figure taken on a developer machine is reported as such and does not close the spec
///   §6 row; that row closes on the CI runner (spec §6 note).
/// - R-RENDER: the time to draw the SwiftUI view after the model is ready is not measured.
/// - R-PASTEBOARD: the pasteboard is `RecordingPasteboard`; the cost of `NSPasteboard.general` itself
///   is not in the copy figure.
@MainActor
@Suite("Today worklog budgets (spec §6)", .serialized, .timeLimit(.minutes(5)))
struct TodayWorklogBudgetTests {

    private static let iterations = 30
    private static let todayCount = 50
    private static let totalCount = 1_500

    // MARK: Store and rig

    @MainActor
    private final class Bench {
        let directory: URL
        let container: ModelContainer
        let clock = TestClock(now: WorklogFixtures.at(hour: 12, minute: 0))
        let coordinator: SessionPersistenceCoordinator
        let pasteboard = RecordingPasteboard()
        let model: TodayModel

        init() throws {
            directory = URL(fileURLWithPath: NSTemporaryDirectory())
                .appendingPathComponent("focusbar-today-budget-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            container = try makeWorklogTestContainer(at: directory.appendingPathComponent("store.sqlite"))
            try Self.seed(container)
            coordinator = SessionPersistenceCoordinator(
                store: SessionStore(container: container),
                enrichmentStore: SessionEnrichmentStore(container: container),
                worklogStore: WorklogStore(container: container), clock: clock)
            model = TodayModel(
                coordinator: coordinator, clock: clock, calendar: { WorklogFixtures.calendar },
                pasteboard: pasteboard, sleeper: ManualSleeper().sleeper,
                notificationCenter: NotificationCenter())
        }

        func tearDown() {
            model.hide()
            try? FileManager.default.removeItem(at: directory)
        }

        /// 1 500 rows and about 775 notes in ONE context with ONE save. Today's 50 sit 28 minutes
        /// apart from 00:01 (the last at 22:53, inside the half-open window); the other 1 450 sit an
        /// hour apart, the first one second before the window opens.
        private static func seed(_ container: ModelContainer) throws {
            let dayStart = WorklogFixtures.dayStart
            let context = ModelContext(container)
            for i in 0..<totalCount {
                let id = UUID()
                let completedAt = i < todayCount
                    ? dayStart.addingTimeInterval(60 + Double(i) * 28 * 60)
                    : dayStart.addingTimeInterval(-1 - Double(i - todayCount) * 3600)
                context.insert(StoredFocusSession(
                    id: id, plannedSeconds: 1500, actualSeconds: i % 5 == 0 ? 900 : 1500,
                    overtimeSeconds: 0, title: "task \(i)", completedAt: completedAt))
                if i % 2 == 1 { context.insert(StoredSessionNote(id: id, noteText: "note \(i)")) }
            }
            try context.save()
        }
    }

    // MARK: Measuring

    /// Suspends until `model.state` is `.loaded` with `lines` lines. Observation, not polling: the
    /// check and the registration of the tracker happen with no suspension between them on the main
    /// actor, so a change cannot slip through, and the wake-up adds no polling granularity.
    private func waitUntilLoaded(_ model: TodayModel, lines: Int) async {
        while model.state.loadedDay?.lines.count != lines {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                withObservationTracking {
                    _ = model.state
                } onChange: {
                    continuation.resume()
                }
            }
        }
    }

    private static func milliseconds(_ duration: Duration) -> Double {
        Double(duration.components.seconds) * 1000 + Double(duration.components.attoseconds) / 1e15
    }

    private struct Stats {
        let p50: Double, p95: Double, max: Double
        init(_ unsorted: [Double]) {
            let samples = unsorted.sorted()
            p50 = samples[samples.count / 2]
            p95 = samples[Int(Double(samples.count) * 0.95)]
            max = samples[samples.count - 1]
        }
        func line(_ name: String, budget: Int) -> String {
            "\(name): p50=\(String(format: "%.2f", p50))ms p95=\(String(format: "%.2f", p95))ms max=\(String(format: "%.2f", max))ms (budget: p95 <= \(budget)ms)"
        }
    }

    // MARK: Tests

    @Test("the Today side is ready within 100 ms (p95) with 1 500 stored sessions, 50 of them today")
    func todayReady() async throws {
        let bench = try Bench()
        defer { bench.tearDown() }
        let clock = ContinuousClock()

        // Unmeasured warm-up: the first read opens the store's connection and primes its caches.
        bench.model.show()
        await waitUntilLoaded(bench.model, lines: Self.todayCount)
        bench.model.hide()

        var samples: [Double] = []
        for _ in 0..<Self.iterations {
            let start = clock.now
            bench.model.show()
            await waitUntilLoaded(bench.model, lines: Self.todayCount)
            samples.append(Self.milliseconds(clock.now - start))
            // Outside the timing: what loaded is the day, not some other 50 rows.
            #expect(bench.model.state.loadedDay?.summary.sessionCount == Self.todayCount)
            bench.model.hide()
        }

        let stats = Stats(samples)
        print(stats.line("Today ready (1500 stored, 50 today)", budget: 100))
        #expect(stats.p95 <= 100, "\(stats.line("Today ready", budget: 100))")
    }

    @Test("copy fills the pasteboard within 100 ms (p95) on the same data, including its re-read of the day")
    func copyFilled() async throws {
        let bench = try Bench()
        defer { bench.tearDown() }
        let clock = ContinuousClock()
        bench.model.show()
        await waitUntilLoaded(bench.model, lines: Self.todayCount)

        // Unmeasured warm-up.
        await bench.model.copy()
        try #require(bench.pasteboard.strings.count == 1, "sanity: the warm-up copy wrote")

        var samples: [Double] = []
        for i in 0..<Self.iterations {
            let start = clock.now
            await bench.model.copy()
            samples.append(Self.milliseconds(clock.now - start))
            // Outside the timing: the pasteboard holds this iteration's text, for the whole day.
            #expect(bench.pasteboard.strings.count == i + 2, "copy \(i) must have written")
        }

        let first = try #require(bench.pasteboard.strings.first)
        #expect(bench.pasteboard.strings.allSatisfy { $0 == first }, "copies of an unchanged day are identical")
        #expect(first.components(separatedBy: "\n").filter { $0.hasPrefix("- ") }.count == Self.todayCount + 3,
                "three summary lines plus one line per session")
        let stats = Stats(samples)
        print(stats.line("Copy (1500 stored, 50 today)", budget: 100))
        #expect(stats.p95 <= 100, "\(stats.line("Copy", budget: 100))")
    }

    @Test("the overtime-as-focus setting is written within 50 ms (p95) through the coordinator")
    func settingWrite() async throws {
        let bench = try Bench()
        defer { bench.tearDown() }
        let clock = ContinuousClock()

        // Unmeasured warm-up: creates the preference row. Writes `false`, the opposite of the value
        // the loop ends on, so the read-back below cannot be satisfied by the warm-up alone (the
        // unset default is `true`, which is why the warm-up is the one that must differ).
        let warm = await bench.coordinator.saveOvertimeCountsAsFocus(false)
        try #require(warm, "sanity: the warm-up write was accepted")

        // An odd count with `i % 2 == 0` means the first timed write (true) differs from the warm-up,
        // every write flips the stored value, and the last one is `true`.
        let timed = Self.iterations + 1
        var samples: [Double] = []
        var accepted: [Bool] = []
        for i in 0..<timed {
            let start = clock.now
            let saved = await bench.coordinator.saveOvertimeCountsAsFocus(i % 2 == 0)
            samples.append(Self.milliseconds(clock.now - start))
            accepted.append(saved)
        }

        #expect(accepted.allSatisfy { $0 }, "every timed write must have been accepted")
        #expect(await bench.coordinator.loadOvertimeCountsAsFocus() == true,
                "the last timed write (true) must have landed over the warm-up's false")

        let stats = Stats(samples)
        print(stats.line("Setting write", budget: 50))
        #expect(stats.p95 <= 50, "\(stats.line("Setting write", budget: 50))")
    }
}
