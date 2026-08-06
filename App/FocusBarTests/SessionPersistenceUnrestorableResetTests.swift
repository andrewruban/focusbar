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
        let container = try makeTestContainer()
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
        //
        // `#require`, not `if let`: a nil reload is exactly what happens if the reset ever degrades
        // to a notice-only row (`StoredLiveSnapshot.carriesSnapshot`), which is the outcome this
        // test exists to rule out — under `if let` it passed silently (review 2026-08-05 round 2,
        // F32).
        let reloaded = try #require(await store.loadLiveSnapshot(),
                                    "the corrupt row must be REPLACED by a real idle snapshot, not just cleared")
        if case .idle = reloaded.state {} else {
            Issue.record("expected the replaced snapshot to be idle, got \(reloaded.state)")
        }
        withExtendedLifetime(controller) {}
    }

    /// AC-05 covers a snapshot that "is corrupt **or was written by an incompatible version**",
    /// and CONTEXT.md defines an unrestorable snapshot as one that fails **the engine's validity
    /// gate**. That gate (`Transitions.isValid`) rejects more than a version mismatch: a negative
    /// `longBreakTally` or any negative duration also resets the session to idle. Such a snapshot
    /// decodes cleanly and passes a version check, so restore used to hand the Engineer the
    /// *restore banner* — "Resumed your focus session." — for a session the engine had just
    /// discarded (review 2026-08-05 round 2, F22).
    ///
    /// A valid snapshot never reconciles to `.idle` unless it was already idle, so "was non-idle,
    /// landed idle, emitted nothing" detects the reset exactly, with no false positives.
    @Test("a snapshot the ENGINE rejects reports 'couldn't restore', not 'resumed'")
    func engineRejectedSnapshotIsNotAnnouncedAsResumed() async throws {
        let (store, _) = try makeStore()

        // Version-compatible and perfectly decodable — but the negative tally fails the engine's
        // validity gate, so reconcile resets to idle.
        let invalid = Snapshot(
            schemaVersion: TimerEngine.currentSchemaVersion,
            state: .focus(remaining: .seconds(600)),
            latched: LatchedSettings(
                focusDuration: .seconds(1500),
                shortBreakDuration: .seconds(300),
                longBreakDuration: .seconds(900),
                focusesBeforeLongBreak: 4,
                overtimeEnabled: true
            ),
            cycle: Cycle(currentSegment: .focus, longBreakTally: -1, position: .focusPhase),
            capturedAt: Date(timeIntervalSince1970: 1_700_000_000),
            title: "deep-work block"
        )
        try await store.saveLiveSnapshot(invalid)

        let (controller, coordinator) = relaunch(over: store)
        await coordinator.restore()
        await coordinator.refreshPendingNotice()

        #expect(coordinator.pendingNotice == .unrestorableState,
                "the engine reset the session, so AC-05's 'couldn't be restored' notice is owed — not the restore banner")
        #expect(try await store.pendingNotices().contains(.restoreBanner) == false,
                "announcing a resumed session the engine discarded is the F22 defect")
        withExtendedLifetime(controller) {}
    }

    /// The other side of the same rule: a snapshot the engine *accepts* must still get the restore
    /// banner. A fix that simply stopped trusting non-idle snapshots would pass the test above and
    /// break AC-01 outright.
    @Test("a snapshot the engine accepts still gets the restore banner")
    func validSnapshotStillAnnouncesTheResume() async throws {
        let (store, _) = try makeStore()
        let valid = Snapshot(
            schemaVersion: TimerEngine.currentSchemaVersion,
            state: .focus(remaining: .seconds(600)),
            latched: LatchedSettings(
                focusDuration: .seconds(1500),
                shortBreakDuration: .seconds(300),
                longBreakDuration: .seconds(900),
                focusesBeforeLongBreak: 4,
                overtimeEnabled: true
            ),
            cycle: Cycle(currentSegment: .focus, longBreakTally: 0, position: .focusPhase),
            capturedAt: Date(timeIntervalSince1970: 1_700_000_000),
            title: "deep-work block"
        )
        try await store.saveLiveSnapshot(valid)

        let controller = SessionController(clock: TestClock(now: Date(timeIntervalSince1970: 1_700_000_060)))
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)
        await coordinator.restore()
        await coordinator.refreshPendingNotice()

        #expect(coordinator.pendingNotice == .restoreBanner,
                "AC-01: a genuinely resumed session is still announced")
        withExtendedLifetime(controller) {}
    }

    @Test("a genuinely new corruption after the reset is reported again")
    func freshCorruptionIsReportedAgain() async throws {
        let (store, container) = try makeStore()
        try seedCorruptSnapshot(in: container)

        let (firstController, first) = relaunch(over: store)
        await first.restore()
        // `restore()`'s success path never sets `pendingNotice` in memory directly — only
        // `refreshPendingNotice()` does, which is what the next popover open triggers. Without
        // this call, `dismissNotice()` below is a guarded no-op against `pendingNotice == nil`,
        // and the row's flags end up cleared by the second `seedCorruptSnapshot`'s upsert instead
        // of by the dismissal this test is named for (review 2026-08-06 round 6, F67).
        await first.refreshPendingNotice()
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
