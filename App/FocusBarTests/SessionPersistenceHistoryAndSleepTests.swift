import Testing
import Foundation
import SwiftData
import FocusCore
import FocusData
@testable import FocusBar

/// Two clauses the suite asserted vacuously or not at all (review 2026-08-05, F11 + F12).
@MainActor
@Suite("AC-05 history survives; AC-02 records a focus finished while asleep")
struct SessionPersistenceHistoryAndSleepTests {

    private func makeStore() throws -> (SessionStore, ModelContainer) {
        let container = try makeTestContainer()
        return (SessionStore(container: container), container)
    }

    /// F11 — AC-05 ends "The completed-focus history remains intact and unaffected." That was
    /// asserted as `store.recordedSessions.isEmpty` against a spy seeded with NO history, which
    /// measures what the coordinator wrote and would pass unchanged if the unreadable-snapshot
    /// path wiped the history outright. Assert it against a real store that actually holds records.
    @Test("an unreadable snapshot does not cost the Engineer their completed-focus history")
    func historySurvivesAnUnreadableSnapshot() async throws {
        let (store, container) = try makeStore()

        // Two real completed focuses already in the history.
        let first = makeFocusSession(title: "first")
        let second = makeFocusSession(title: "second")
        try await store.recordCompletedFocus(first, advancingTo: makeSnapshot())
        try await store.recordCompletedFocus(second, advancingTo: makeSnapshot())

        // The live snapshot goes corrupt underneath them.
        let context = ModelContext(container)
        let row = try #require(try context.fetch(FetchDescriptor<StoredLiveSnapshot>()).first)
        row.snapshotData = Data("not a snapshot".utf8)
        row.schemaVersion = 1
        try context.save()

        let controller = SessionController(clock: TestClock())
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)
        await coordinator.restore()

        let history = try await store.loadHistory()
        #expect(Set(history.sessions.map(\.id)) == Set([first.id, second.id]),
                "AC-05: the history remains intact and unaffected by an unrestorable snapshot")
        #expect(history.sessions.count == 2)
        withExtendedLifetime(controller) {}
    }

    /// F12 — AC-02 ends "If a focus finished while the Mac was asleep, it is recorded exactly as a
    /// launch-time restore would record it." The wake tests covered only silent realignment and the
    /// backward clock; nothing asserted the recording clause.
    @Test("a focus that finished while the Mac slept is recorded, still silently")
    func focusFinishedWhileAsleepIsRecorded() async throws {
        let clock = TestClock(now: Date(timeIntervalSince1970: 1_700_000_000))
        let controller = SessionController(clock: clock)
        let store = SpySessionStoring()
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)
        // A completed launch restore against a fresh install (nothing yet stubbed) — sets
        // `hasCompletedRestore`, the precondition `realignAfterWake` now requires (F128), matching
        // production: `restore()` always runs immediately at launch, well before any wake.
        await coordinator.restore()

        // Overtime OFF and the planned length already passed while asleep -> the engine emits a
        // completed focus on reconcile.
        await store.setStubbedSnapshot(makeSnapshot(
            state: .focus(remaining: .seconds(1500)),
            capturedAt: Date(timeIntervalSince1970: 1_699_998_000),   // 2000s ago > 1500s planned
            overtimeEnabled: false
        ))

        await coordinator.realignAfterWake()

        #expect(await store.recordedSessions.count == 1,
                "the focus that finished during the sleep must be recorded, exactly once")
        // AC-02 is explicit that waking aligns silently, however many times the Mac wakes.
        await coordinator.refreshPendingNotice()
        #expect(coordinator.pendingNotice == nil, "a wake never shows a confirmation")
        withExtendedLifetime(controller) {}
    }

    /// Uses a REAL store, not the spy: the spy returns a fixed stub, so it can never reflect the
    /// advanced snapshot the first wake writes — which is precisely what stops the second wake
    /// from re-emitting the same completion.
    @Test("waking repeatedly does not record the same finished focus twice")
    func repeatedWakesDoNotDuplicate() async throws {
        let (store, _) = try makeStore()
        let clock = TestClock(now: Date(timeIntervalSince1970: 1_700_000_000))

        let controller = SessionController(clock: clock)
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)
        // A completed launch restore against a fresh install — sets `hasCompletedRestore`, the
        // precondition `realignAfterWake` now requires (F128).
        await coordinator.restore()

        // Seed the store with a pre-sleep focus whose planned length passes during the sleep.
        try await store.saveLiveSnapshot(makeSnapshot(
            state: .focus(remaining: .seconds(1500)),
            capturedAt: Date(timeIntervalSince1970: 1_699_998_000),
            overtimeEnabled: false
        ))

        await coordinator.realignAfterWake()
        let afterFirst = try await store.loadHistory().sessions.count
        #expect(afterFirst == 1, "the focus finished during the sleep is recorded on the first wake")

        clock.advance(by: .seconds(30))
        await coordinator.realignAfterWake()

        #expect(try await store.loadHistory().sessions.count == 1,
                "AC-06's exactly-once must hold across repeated wakes too")
        withExtendedLifetime(controller) {}
    }
}
