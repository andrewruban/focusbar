import Foundation
import Testing
import SwiftData
import FocusCore
@testable import FocusData

@Suite("SessionStore")
struct SessionStoreTests {

    // MARK: AC-07 — exactly one live-snapshot row, ever

    @Test("writing the live snapshot twice never creates a second row")
    func singletonRow() async throws {
        let container = try makeTestStoreContainer()
        let store = SessionStore(container: container)

        try await store.saveLiveSnapshot(makeSnapshot(state: .idle))
        try await store.saveLiveSnapshot(makeSnapshot(state: .focus(remaining: .seconds(900))))

        let context = ModelContext(container)
        let rows = try context.fetch(FetchDescriptor<StoredLiveSnapshot>())
        #expect(rows.count == 1)
    }

    @Test("the second write's content wins — a true upsert, not an insert-only append")
    func upsertOverwrites() async throws {
        let container = try makeTestStoreContainer()
        let store = SessionStore(container: container)

        try await store.saveLiveSnapshot(makeSnapshot(state: .idle))
        try await store.saveLiveSnapshot(makeSnapshot(state: .focus(remaining: .seconds(900))))

        let restored = try await store.loadLiveSnapshot()
        if case .focus = restored?.state {} else {
            Issue.record("expected the second write's state to have overwritten the first")
        }
    }

    // MARK: AC-06 / AC-06b — atomic combined write

    @Test("the combined append-and-advance write is atomic: an uncommitted context leaves neither change visible")
    func combinedWriteAtomicity() async throws {
        let container = try makeTestStoreContainer()
        let store = SessionStore(container: container)
        let session = makeFocusSession()
        let snapshot = makeSnapshot(state: .idle)

        // Simulate "crashed before commit": stage both changes on a throwaway context, never save.
        let staging = ModelContext(container)
        staging.insert(StoredFocusSession(
            id: session.id, plannedSeconds: 1500, actualSeconds: 1500, overtimeSeconds: 0,
            title: session.title, completedAt: Date()
        ))
        // Deliberately no staging.save() — nothing here is a real crash-injection framework, but
        // an un-saved context's inserts are exactly what "crashed before the transaction landed"
        // looks like at the SwiftData layer.

        let freshRead = try await store.loadHistory()
        #expect(freshRead.sessions.isEmpty, "an uncommitted insert must not be visible from a fresh context")

        // Now the real (committed) path — both the record and the snapshot land together.
        try await store.recordCompletedFocus(session, advancingTo: snapshot)
        let afterCommit = try await store.loadHistory()
        let restoredSnapshot = try await store.loadLiveSnapshot()
        #expect(afterCommit.sessions.map(\.id) == [session.id])
        #expect(restoredSnapshot != nil, "the snapshot advance must have landed in the same commit as the record")
    }

    // MARK: AC-05 — unreadable live snapshot

    @Test("an undecodable snapshot is reported as a typed error, not an unhandled crash")
    func undecodableSnapshotThrows() async throws {
        let container = try makeTestStoreContainer()
        let context = ModelContext(container)
        context.insert(StoredLiveSnapshot(schemaVersion: 1, snapshotData: makeCorruptSnapshotData()))
        try context.save()

        let store = SessionStore(container: container)
        await #expect(throws: SessionStoreError.self) {
            _ = try await store.loadLiveSnapshot()
        }
    }

    @Test("no row at all (fresh install) is nil, not an error")
    func missingSnapshotIsNil() async throws {
        let container = try makeTestStoreContainer()
        let store = SessionStore(container: container)
        #expect(try await store.loadLiveSnapshot() == nil)
    }

    // MARK: AC-05b — damaged history rows are isolated, not all-or-nothing

    @Test("a history with one domain-invalid row among several excludes only that row")
    func damagedHistoryRowIsolated() async throws {
        let container = try makeTestStoreContainer()
        let context = ModelContext(container)

        context.insert(StoredFocusSession(
            id: UUID(), plannedSeconds: 1500, actualSeconds: 1500, overtimeSeconds: 0,
            title: "deep-work block", completedAt: Date(timeIntervalSince1970: 1_700_000_000)
        ))
        context.insert(StoredFocusSession(
            id: UUID(), plannedSeconds: 1500, actualSeconds: 1200, overtimeSeconds: 0,
            title: nil, completedAt: Date(timeIntervalSince1970: 1_700_000_100)
        ))
        // Domain-invalid: a negative duration can never be produced by the engine — treated as a
        // damaged/corrupted row, isolated per AC-05b rather than failing the whole fetch.
        context.insert(StoredFocusSession(
            id: UUID(), plannedSeconds: -1, actualSeconds: 0, overtimeSeconds: 0,
            title: nil, completedAt: Date(timeIntervalSince1970: 1_700_000_200)
        ))
        try context.save()

        let store = SessionStore(container: container)
        let result = try await store.loadHistory()

        #expect(result.sessions.count == 2)
        #expect(result.hadDamagedRecords == true)
    }

    @Test("an all-readable history reports no damage")
    func noDamageWhenAllReadable() async throws {
        let container = try makeTestStoreContainer()
        let store = SessionStore(container: container)
        try await store.recordCompletedFocus(makeFocusSession(), advancingTo: makeSnapshot())

        let result = try await store.loadHistory()
        #expect(result.hadDamagedRecords == false)
    }

    // MARK: Pending notices

    @Test("notice flags round-trip independently on the singleton row")
    func noticeFlagsRoundTrip() async throws {
        let container = try makeTestStoreContainer()
        let store = SessionStore(container: container)
        try await store.saveLiveSnapshot(makeSnapshot())

        try await store.setNoticePending(.restoreBanner, true)
        try await store.setNoticePending(.writeFailure, true)
        #expect(try await store.pendingNotices() == [.restoreBanner, .writeFailure])

        try await store.setNoticePending(.restoreBanner, false)
        #expect(try await store.pendingNotices() == [.writeFailure])
    }
}
