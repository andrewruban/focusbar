import Testing
import Foundation
import SwiftData
import FocusCore
import FocusData
@testable import FocusBar

/// AC-05: the "couldn't restore" notice "appears once per unrestorable snapshot, **not once per
/// launch**", and CONTEXT.md restates it as a one-time notice. The load-failure branch queued the
/// notice but never replaced the corrupt row, so the same bytes were re-read — and the same notice
/// re-queued — on every subsequent launch after the Engineer dismissed it (review 2026-08-05, F04).
/// Its own copy ("was reset") was also untrue on disk until some unrelated write happened.
@MainActor
@Suite("Unrestorable snapshot is reset on disk (AC-05, F04)")
struct SessionPersistenceUnrestorableResetTests {

    private func makeStore() throws -> (SessionStore, ModelContainer) {
        let config = ModelConfiguration(schema: Schema(versionedSchema: SchemaV1.self), isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: Schema(versionedSchema: SchemaV1.self),
            migrationPlan: SessionSchemaMigrationPlan.self,
            configurations: config
        )
        return (SessionStore(container: container), container)
    }

    private func seedCorruptSnapshot(in container: ModelContainer) throws {
        let context = ModelContext(container)
        context.insert(StoredLiveSnapshot(
            schemaVersion: 1,
            snapshotData: Data("not a snapshot".utf8)
        ))
        try context.save()
    }

    /// A fresh controller + coordinator over the same store — the next launch. BOTH are returned:
    /// the coordinator holds `controller` weakly, so a caller that dropped it would silently get a
    /// coordinator whose restore() no-ops.
    private func relaunch(over store: SessionStore) -> (SessionController, SessionPersistenceCoordinator) {
        let controller = SessionController(clock: TestClock())
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)
        return (controller, coordinator)
    }

    @Test("the corrupt row is replaced, so a dismissed notice does not come back next launch")
    func noticeAppearsOncePerSnapshotNotPerLaunch() async throws {
        let (store, container) = try makeStore()
        try seedCorruptSnapshot(in: container)

        // Launch 1 — the Engineer is told, and dismisses it.
        let (firstController, first) = relaunch(over: store)
        await first.restore()
        await first.refreshPendingNotice()
        #expect(first.pendingNotice == .unrestorableState, "the first launch must report the corruption")
        await first.dismissNotice()
        #expect(first.pendingNotice == nil)

        // Launch 2 — nothing new has gone wrong; the notice must not return.
        let (secondController, second) = relaunch(over: store)
        await second.restore()
        await second.refreshPendingNotice()
        #expect(second.pendingNotice == nil,
                "AC-05: once per unrestorable snapshot, not once per launch")
        withExtendedLifetime((firstController, secondController)) {}
    }

    @Test("the reset is real on disk — the snapshot reads back as a clean idle state")
    func corruptRowIsActuallyReplaced() async throws {
        let (store, container) = try makeStore()
        try seedCorruptSnapshot(in: container)

        let (controller, coordinator) = relaunch(over: store)
        await coordinator.restore()

        // "was reset" must be true of the store, not just of the in-memory engine: loading again
        // must not throw, and must describe an idle session.
        let reloaded = try await store.loadLiveSnapshot()
        if let reloaded {
            if case .idle = reloaded.state {} else {
                Issue.record("expected the replaced snapshot to be idle, got \(reloaded.state)")
            }
        }
        withExtendedLifetime(controller) {}
    }

    @Test("a genuinely new corruption after the reset is reported again")
    func freshCorruptionIsReportedAgain() async throws {
        let (store, container) = try makeStore()
        try seedCorruptSnapshot(in: container)

        let (firstController, first) = relaunch(over: store)
        await first.restore()
        await first.dismissNotice()

        // The store goes bad a second time — a distinct unrestorable snapshot, so the Engineer
        // must hear about it. The fix must silence repeats, not silence the notice.
        try seedCorruptSnapshot(in: container)
        let (secondController, second) = relaunch(over: store)
        await second.restore()
        await second.refreshPendingNotice()
        #expect(second.pendingNotice == .unrestorableState)
        withExtendedLifetime((firstController, secondController)) {}
    }
}
