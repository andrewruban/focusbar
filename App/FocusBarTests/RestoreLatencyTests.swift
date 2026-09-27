import Testing
import Foundation
import SwiftData
import FocusCore
import FocusData
@testable import FocusBar

/// spec §6: "Restore latency (launch → correct state visible) ≤ 500 ms with ≥ 1000 completed
/// sessions stored". test-plan.md's "## NFR validation (load)" section assigned this to T11 and it
/// was never written (review 2026-08-05, F14).
///
/// `restoreLatencyAtOneThousandRecords` below measures `restore()` against an already-open,
/// pre-seeded 1000-record store — not launch-to-first-render through the real composition root.
/// `ModelContainer` construction and migration-plan resolution were once outside any budget in
/// this suite (review round 18, F161) — that gap is now closed by this suite's own
/// `launchToCorrectStateIncludingStoreOpen`, which drives the real launch path including store
/// open (T15; corrected here, review round 8, R8-15, after this header was found still claiming
/// the gap as open a sibling test in the same file had already closed).
///
/// That is a *different* cost from `spec.md` §8's F18 item, which tracks the whole-history
/// `loadHistory` decode — that one runs inside `restore()` via `checkHistoryForDamage`, so it is
/// inside this timed window and *is* measured. Do not read F18 as covering the gap above
/// (review round 19, F163).
@MainActor
@Suite("Restore latency (spec §6)", .serialized)
struct RestoreLatencyTests {

    @Test("restore stays within 500 ms with 1000 completed sessions stored")
    func restoreLatencyAtOneThousandRecords() async throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("focusbar-latency-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) } // review round 10, R10 minors — E1
        let container = try makeTestContainer(at: dir.appendingPathComponent("store.sqlite"))
        let store = SessionStore(container: container)

        // Seed 1000 completed sessions plus a live snapshot to restore.
        let title = String(repeating: "s", count: 200)
        for _ in 0..<1000 {
            try await store.recordCompletedFocus(
                makeFocusSession(id: UUID(), title: title),
                advancingTo: makeSnapshot(state: .focus(remaining: .seconds(1500)))
            )
        }

        let clock = TestClock()
        let controller = SessionController(clock: clock)
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)

        let start = Date()
        await coordinator.restore()
        let elapsedMs = Date().timeIntervalSince(start) * 1000

        print("restore with 1000 stored records: \(Int(elapsedMs)) ms (budget: ≤500 ms)")
        #expect(elapsedMs <= 500,
                "spec §6 budgets ≤500 ms to restore with ≥1000 records; measured \(Int(elapsedMs)) ms")
        withExtendedLifetime(controller) {}
    }

    /// T15 closes the F161/F163 gap this suite's own header documents: this measures
    /// launch-to-correct-state through the REAL production path —
    /// `AppComposition.makeStoreContainer` (container open + migration-plan resolution) followed
    /// by the full `wirePersistence` restore — not `restore()` alone against an already-open
    /// container.
    @Test("launch-to-correct-state, including store open, stays within 500 ms with 1000 stored records")
    func launchToCorrectStateIncludingStoreOpen() async throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("focusbar-launch-latency-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) } // review round 10, R10 minors — E1
        let url = dir.appendingPathComponent("store.sqlite")

        // Seed 1000 completed sessions plus a live snapshot, as `restoreLatencyAtOneThousandRecords`
        // does, but through the exact container shape `makeStoreContainer` itself resolves.
        do {
            let seedResolved = try AppComposition.makeStoreContainer(url: url)
            let seedStore = SessionStore(container: seedResolved.container)
            let title = String(repeating: "s", count: 200)
            for _ in 0..<1000 {
                try await seedStore.recordCompletedFocus(
                    makeFocusSession(id: UUID(), title: title),
                    advancingTo: makeSnapshot(state: .focus(remaining: .seconds(1500)))
                )
            }
        }

        let start = Date()
        let resolved = try AppComposition.makeStoreContainer(url: url)
        #expect(resolved.isDurable, "the seeded on-disk container must open durably, not fall back to in-memory")
        let (controller, menuBar) = AppComposition.makeMenuBar(clock: TestClock())
        let wiring = await AppComposition.wirePersistenceForTesting(
            controller: controller, menuBar: menuBar,
            store: SessionStore(container: resolved.container),
            settingsStore: SettingsStore(container: resolved.container),
            enrichmentStore: NoOpSessionEnrichmentStoring(), storeIsDurable: resolved.isDurable,
            // review round 4, R4-F10: this suite seeds 1000 synthetic sessions; without an injected
            // boundary store it wrote one of their UUIDs into the SHIPPED app's own preference
            // domain as the live note-prompt cutoff (measured).
            notePromptBoundaryStore: FakeNotePromptBoundaryStoring()
        )
        await wiring.restored.value
        let elapsedMs = Date().timeIntervalSince(start) * 1000

        print("launch-to-correct-state (store open + restore) with 1000 stored records: \(Int(elapsedMs)) ms (budget: ≤500 ms)")
        #expect(elapsedMs <= 500,
                "spec §6 budgets ≤500 ms launch-to-correct-state including store open; measured \(Int(elapsedMs)) ms")
        if case .focus = controller.state {} else {
            Issue.record("expected the seeded live snapshot to have restored .focus, got \(controller.state)")
        }
        // spec §6 and test-plan.md both word this row as "launch to correct MENU-BAR state" —
        // asserted positively against the real TitleFormatter output (review round 11, R11-7: the
        // round-10 fix's `!contains("Ready")` passes for ANY non-idle string, including a blank
        // title or the wrong non-idle state — it checks "not idle", not "correct").
        #expect(
            menuBar.statusItem.button?.attributedTitle.string == TitleFormatter.attributedTitle(for: controller.state).string,
            "the menu-bar title itself must match what the restored state actually formats to, not merely avoid the idle string"
        )
        withExtendedLifetime(controller) {}
    }

    /// T15 (spec §6, AC-11): a store seeded under `SchemaV1` only (as a pre-settings-presets
    /// install would be) must upgrade to `SchemaV2` within 2000 ms when reopened under the real
    /// migration plan — or, if it doesn't, the failure must be reported through AC-11's
    /// `.historyUnavailable` path (T8) rather than hanging silently.
    @Test("SchemaV1 -> SchemaV2 upgrade completes within 2000 ms at 1000 existing records")
    func schemaUpgradeLatency() async throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("focusbar-upgrade-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) } // review round 10, R10 minors — E1
        let url = dir.appendingPathComponent("store.sqlite")

        // Seed under SchemaV1 alone — no StoredSettings table exists yet, matching a real
        // pre-settings-presets install.
        do {
            let v1Schema = Schema(versionedSchema: SchemaV1.self)
            let container = try ModelContainer(
                for: v1Schema,
                migrationPlan: SessionSchemaMigrationPlan.self,
                configurations: ModelConfiguration(schema: v1Schema, url: url)
            )
            let store = SessionStore(container: container)
            for _ in 0..<1000 {
                try await store.recordCompletedFocus(
                    makeFocusSession(id: UUID(), title: "deep-work block"),
                    advancingTo: makeSnapshot(state: .idle)
                )
            }
        }

        let start = Date()
        let resolved = try AppComposition.makeStoreContainer(url: url)
        let elapsedMs = Date().timeIntervalSince(start) * 1000

        print("SchemaV1 -> SchemaV2 upgrade at 1000 records: \(Int(elapsedMs)) ms (budget: ≤2000 ms)")
        if resolved.isDurable {
            #expect(elapsedMs <= 2000,
                    "spec §6 budgets ≤2000 ms for the upgrade at ≥1000 records; measured \(Int(elapsedMs)) ms")
            // The migration must be genuinely durable — a StoredSettings row now round-trips...
            let settingsStore = SettingsStore(container: resolved.container)
            try await settingsStore.saveSettings(AppSettings(
                focusDuration: .seconds(1500), shortBreakDuration: .seconds(300),
                longBreakDuration: .seconds(900), focusesBeforeLongBreak: 4,
                overtimeEnabled: true, autoStartEnabled: false
            ))
            #expect(try await settingsStore.loadSettings() != nil)
            // ...and, separately, the 1000 PRE-EXISTING records the migration was supposed to
            // carry forward must actually still be there — a new row round-tripping proves only
            // that the fresh SchemaV2 tables work, not that the upgrade preserved history (review
            // 2026-08-22, F13).
            let migratedStore = SessionStore(container: resolved.container)
            let history = try await migratedStore.loadHistory()
            #expect(history.sessions.count == 1000,
                    "the migration must preserve every pre-existing record, not just accept new writes")
        } else {
            // A `resolved.isDurable == false` here means the migration itself failed or overran
            // its budget — a genuine defect, not an accepted contingency this test should pass
            // through quietly (review 2026-08-22, F13: the previous shape treated this branch as
            // a passing outcome). Flag it as a failure; the notice check below is a secondary
            // assertion that the failure is at least reported honestly (AC-11), not what makes
            // this branch acceptable.
            Issue.record("""
                SchemaV1 -> SchemaV2 migration did not produce a durable container at 1000 \
                records (elapsed \(Int(elapsedMs)) ms) — this is a migration failure, not an \
                accepted degraded mode.
                """)
            let (controller, menuBar) = AppComposition.makeMenuBar(clock: TestClock())
            let wiring = await AppComposition.wirePersistenceForTesting(
                controller: controller, menuBar: menuBar,
                store: SessionStore(container: resolved.container), enrichmentStore: NoOpSessionEnrichmentStoring(), storeIsDurable: false,
                notePromptBoundaryStore: FakeNotePromptBoundaryStoring() // review round 4, R4-F10
            )
            await wiring.coordinator.refreshPendingNotice()
            #expect(wiring.coordinator.pendingNotice == .historyUnavailable)
            withExtendedLifetime(controller) {}
        }
    }
}
