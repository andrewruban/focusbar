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

        // NOTE: this test covers the committed path only. It used to open by staging inserts on a
        // throwaway, never-saved ModelContext and asserting they were invisible — which asserts
        // SwiftData's own transaction semantics rather than anything this store does, and stayed
        // green even when recordCompletedFocus was split into two save() calls. The genuine
        // mid-write failure injection lives in crashBetweenInsertAndCommitLosesNeither below
        // (review 2026-08-05, F10).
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

    // MARK: AC-12 — oldest-first ordering (review round 6, R6-F1)

    /// `loadHistory()`'s `SortDescriptor(\.completedAt, order: .forward)` is the ONLY thing that
    /// makes AC-12's "the oldest unnoted focus first" true — `NotePromptModel` trusts the array
    /// order it gets back with no re-sort of its own, and `establishBoundaryIfNeeded()` takes
    /// `sessions.last?.id` as its upgrade cutoff. Before this test, every ordering assertion in the
    /// repo ran against `SpySessionStoring`, a stub that returns whatever array it is handed — so
    /// flipping this store's `.forward` to `.reverse` shipped green through all three test targets
    /// (FocusCore, FocusData, the app bundle). Under a reversed order,
    /// `establishBoundaryIfNeeded()` would name the OLDEST session as the cutoff and
    /// `boundedEligibleSessions` would return an empty tail — the note prompt would never offer
    /// anything again. Inserted directly via `ModelContext`, matching `damagedHistoryRowIsolated`
    /// above, because `recordCompletedFocus` stamps `completedAt: Date()` itself and offers no way
    /// to control it from a caller.
    @Test("loadHistory returns sessions oldest-first by completedAt")
    func loadHistoryReturnsOldestFirst() async throws {
        let container = try makeTestStoreContainer()
        let context = ModelContext(container)

        let oldest = UUID()
        let middle = UUID()
        let newest = UUID()
        // Inserted out of chronological order, so an accidental insertion-order read would fail too.
        context.insert(StoredFocusSession(
            id: newest, plannedSeconds: 1500, actualSeconds: 1500, overtimeSeconds: 0,
            title: "newest", completedAt: Date(timeIntervalSince1970: 1_700_000_200)
        ))
        context.insert(StoredFocusSession(
            id: oldest, plannedSeconds: 1500, actualSeconds: 1500, overtimeSeconds: 0,
            title: "oldest", completedAt: Date(timeIntervalSince1970: 1_700_000_000)
        ))
        context.insert(StoredFocusSession(
            id: middle, plannedSeconds: 1500, actualSeconds: 1500, overtimeSeconds: 0,
            title: "middle", completedAt: Date(timeIntervalSince1970: 1_700_000_100)
        ))
        try context.save()

        let store = SessionStore(container: container)
        let result = try await store.loadHistory()

        #expect(result.sessions.map(\.id) == [oldest, middle, newest],
                "AC-12 needs the oldest unnoted focus FIRST — reversing this order silently empties the note prompt forever")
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

    // MARK: Title length is an INPUT bound, never a corruption signal (review 2026-08-05, F01)

    @Test("a title longer than the 200-char input bound is still a readable record, not a damaged one")
    func overlongTitleIsNotCorruption() async throws {
        let container = try makeTestStoreContainer()
        let context = ModelContext(container)
        let overlong = String(repeating: "a", count: 250)
        let id = UUID()
        context.insert(StoredFocusSession(
            id: id, plannedSeconds: 1500, actualSeconds: 1500, overtimeSeconds: 0,
            title: overlong, completedAt: Date(timeIntervalSince1970: 1_700_000_000)
        ))
        try context.save()

        let store = SessionStore(container: container)
        let result = try await store.loadHistory()

        // spec §6 puts the 200-char bound at INPUT. A row that somehow exceeds it is an
        // input-validation miss, and must never be upgraded into the loss of a completed focus.
        #expect(result.sessions.map(\.id) == [id])
        #expect(result.hadDamagedRecords == false)
        #expect(result.sessions.first?.title == overlong, "the title must never be truncated at save or load")
    }

    @Test("a 200-character title round-trips through the store unchanged (spec §6)")
    func maxLengthTitleRoundTrips() async throws {
        let container = try makeTestStoreContainer()
        let store = SessionStore(container: container)
        let title = String(repeating: "x", count: 200)
        let session = makeFocusSession(title: title)

        try await store.recordCompletedFocus(session, advancingTo: makeSnapshot())
        let loaded = try await store.loadHistory()

        #expect(loaded.sessions.count == 1)
        #expect(loaded.sessions.first?.title == title)
        #expect(loaded.sessions.first?.title?.count == 200)
        #expect(loaded.hadDamagedRecords == false)
    }

    // MARK: One transaction — snapshot advance + pending notice (ADR-0005, review F07)

    @Test("saveLiveSnapshot can mark a notice pending in the SAME commit")
    func snapshotAndNoticeLandTogether() async throws {
        let container = try makeTestStoreContainer()
        let store = SessionStore(container: container)

        try await store.saveLiveSnapshot(makeSnapshot(state: .focus(remaining: .seconds(900))),
                                         markingPending: .restoreBanner)

        // Both halves must be visible from a fresh read — the banner is not a second write that a
        // hard kill could land between (ADR-0005: "a session restored while the banner is lost").
        #expect(try await store.pendingNotices() == [.restoreBanner])
        let restored = try await store.loadLiveSnapshot()
        if case .focus = restored?.state {} else {
            Issue.record("the snapshot advance must have landed with the notice")
        }
    }

    @Test("recordCompletedFocus can mark a notice pending in the SAME commit")
    func recordAndNoticeLandTogether() async throws {
        let container = try makeTestStoreContainer()
        let store = SessionStore(container: container)
        let session = makeFocusSession()

        try await store.recordCompletedFocus(session, advancingTo: makeSnapshot(state: .idle),
                                             markingPending: .restoreBanner)

        #expect(try await store.pendingNotices() == [.restoreBanner])
        #expect(try await store.loadHistory().sessions.map(\.id) == [session.id])
        #expect(try await store.loadLiveSnapshot() != nil)
    }

    @Test("passing no notice leaves the pending flags untouched")
    func noNoticeLeavesFlagsAlone() async throws {
        let container = try makeTestStoreContainer()
        let store = SessionStore(container: container)

        try await store.saveLiveSnapshot(makeSnapshot(), markingPending: .damagedHistory)
        try await store.saveLiveSnapshot(makeSnapshot(state: .focus(remaining: .seconds(60))),
                                         markingPending: nil)

        #expect(try await store.pendingNotices() == [.damagedHistory],
                "a plain transition write must neither set nor clear a notice")
    }

    // MARK: A notice-only row is not a corrupt snapshot (review F05)

    @Test("a notice written to a store that has no snapshot does not poison the next load")
    func noticeOnFreshStoreDoesNotFakeCorruption() async throws {
        let container = try makeTestStoreContainer()
        let store = SessionStore(container: container)

        // Reachable whenever the first durable event on a fresh store is a notice — e.g. a
        // damaged-history notice at launch, or a write-failure notice after a transient failure.
        try await store.setNoticePending(.damagedHistory, true)

        // "No session was ever stored" must stay distinguishable from "a stored session is
        // corrupt": the latter makes the app tell the Engineer their session couldn't be restored.
        #expect(try await store.loadLiveSnapshot() == nil,
                "a notice-only row must read as 'nothing stored', not as an unreadable snapshot")
        #expect(try await store.pendingNotices() == [.damagedHistory])
    }

    @Test("a real snapshot written after a notice-only row still round-trips")
    func snapshotAfterNoticeOnlyRow() async throws {
        let container = try makeTestStoreContainer()
        let store = SessionStore(container: container)

        try await store.setNoticePending(.writeFailure, true)
        try await store.saveLiveSnapshot(makeSnapshot(state: .focus(remaining: .seconds(600))))

        let restored = try await store.loadLiveSnapshot()
        if case .focus = restored?.state {} else {
            Issue.record("expected the later snapshot to be readable, got \(String(describing: restored?.state))")
        }
        #expect(try await store.pendingNotices() == [.writeFailure], "the earlier notice must survive")
    }

    @Test("a genuinely corrupt snapshot still throws — the F05 fix must not swallow real corruption")
    func realCorruptionStillThrows() async throws {
        let container = try makeTestStoreContainer()
        let context = ModelContext(container)
        context.insert(StoredLiveSnapshot(schemaVersion: 1, snapshotData: makeCorruptSnapshotData()))
        try context.save()

        let store = SessionStore(container: container)
        await #expect(throws: SessionStoreError.self) {
            _ = try await store.loadLiveSnapshot()
        }
    }

    // MARK: Real crash injection (AC-06 / AC-06b, review F10)
    //
    // The previous "crash" tests staged inserts on a throwaway ModelContext and never saved it,
    // then asserted the rows were invisible — that asserts SwiftData's transaction semantics, not
    // this store's, and stayed green even if recordCompletedFocus were split into two save() calls
    // (the precise regression ADR-0002 exists to prevent). These inject a failure INSIDE the write,
    // after the record has been inserted but before the commit, by handing it a snapshot that
    // cannot be encoded — so a split implementation leaves the record visible and fails.

    /// A snapshot whose non-finite capturedAt makes JSONEncoder throw inside upsertSnapshotRow.
    private func makeUnencodableSnapshot() -> Snapshot {
        makeSnapshot(capturedAt: Date(timeIntervalSince1970: .infinity))
    }

    @Test("a failure between the record insert and the commit leaves NEITHER half visible")
    func crashBetweenInsertAndCommitLosesNeither() async throws {
        let container = try makeTestStoreContainer()
        let store = SessionStore(container: container)
        let session = makeFocusSession()

        await #expect(throws: (any Error).self) {
            try await store.recordCompletedFocus(session, advancingTo: makeUnencodableSnapshot())
        }

        // AC-06b: an interruption may cost a duplicate, never a record — and it must never leave
        // a half-written transaction behind either.
        #expect(try await store.loadHistory().sessions.isEmpty,
                "the record must not be visible when the write it rode in never committed")
        #expect(try await store.loadLiveSnapshot() == nil,
                "the snapshot advance must not be visible either")
    }

    @Test("the store still works normally after an injected mid-write failure")
    func storeRecoversAfterInjectedFailure() async throws {
        let container = try makeTestStoreContainer()
        let store = SessionStore(container: container)

        _ = try? await store.recordCompletedFocus(makeFocusSession(), advancingTo: makeUnencodableSnapshot())

        let good = makeFocusSession()
        try await store.recordCompletedFocus(good, advancingTo: makeSnapshot())
        #expect(try await store.loadHistory().sessions.map(\.id) == [good.id],
                "exactly the one committed record — the failed write left nothing behind")
    }

    @Test("recording the same completed focus twice keeps exactly one row (AC-06)")
    func recordingSameFocusTwiceKeepsOne() async throws {
        let container = try makeTestStoreContainer()
        let store = SessionStore(container: container)
        let session = makeFocusSession()

        // The AC-06 window: the focus was recorded, the app died before the snapshot advance was
        // durable, and the restore re-emits the same completed focus. Its id is deterministic for
        // a reconcile-emitted completion, so the second write must not add a second copy.
        try await store.recordCompletedFocus(session, advancingTo: makeSnapshot())
        try await store.recordCompletedFocus(session, advancingTo: makeSnapshot())

        #expect(try await store.loadHistory().sessions.count == 1,
                "a completed focus appears exactly once, however often the restore replays it")
    }
}

/// Review round 4, R4-F3. `SessionStore.updateSessionTitle` is the real adapter behind AC-14's
/// persisted chained intent, and it was executed by NO test: every existing exercise of that path
/// used `SpySessionStoring` in the app bundle, and the port then carried a default no-op extension
/// (removed in this same round, R4-F3 — it is gone from `public extension SessionStoring`), so
/// replacing this adapter's body with `{}` left the entire gate green. Round 3's R3-F1 asked for
/// exactly these three behaviours and only its app-layer half was written.
@Suite("SessionStore.updateSessionTitle (AC-14, review round 4 R4-F3)")
struct SessionStoreUpdateTitleTests {

    @Test("updates the title on the already-recorded row")
    func updatesTheRow() async throws {
        let container = try makeTestStoreContainer()
        let store = SessionStore(container: container)
        let session = makeFocusSession(title: nil) // the engine clears a chained focus's own title
        try await store.recordCompletedFocus(session, advancingTo: makeSnapshot())

        try await store.updateSessionTitle("write the report", for: session.id)

        let context = ModelContext(container)
        let rows = try context.fetch(FetchDescriptor<StoredFocusSession>())
        #expect(rows.count == 1, "sanity: one recorded session")
        #expect(
            rows.first?.title == "write the report",
            "the inherited intent must land on the session's OWN stored row — this is the persisted outcome AC-14 promises"
        )
    }

    @Test("an unknown session id is a silent no-op that never inserts a row")
    func unknownIDNeverInserts() async throws {
        let container = try makeTestStoreContainer()
        let store = SessionStore(container: container)
        let session = makeFocusSession(title: nil)
        try await store.recordCompletedFocus(session, advancingTo: makeSnapshot())

        // Documented as a silent no-op: the title write raced ahead of, or never reached, this
        // session's own recordCompletedFocus.
        try await store.updateSessionTitle("orphaned intent", for: UUID())

        let context = ModelContext(container)
        let rows = try context.fetch(FetchDescriptor<StoredFocusSession>())
        #expect(
            rows.count == 1,
            "an unmatched id must never INSERT — a phantom session row would corrupt history and the note prompt's oldest-first ordering"
        )
        #expect(
            rows.first?.title == nil,
            "and must leave the existing row's own title untouched"
        )
    }

    @Test("updating one session's title leaves every other session's title alone")
    func updatesOnlyTheTargetedRow() async throws {
        let container = try makeTestStoreContainer()
        let store = SessionStore(container: container)
        let first = makeFocusSession(title: "first intent")
        let second = makeFocusSession(title: nil)
        try await store.recordCompletedFocus(first, advancingTo: makeSnapshot())
        try await store.recordCompletedFocus(second, advancingTo: makeSnapshot())

        try await store.updateSessionTitle("second intent", for: second.id)

        let context = ModelContext(container)
        let rows = try context.fetch(FetchDescriptor<StoredFocusSession>())
        #expect(rows.count == 2)
        #expect(rows.first { $0.id == first.id }?.title == "first intent", "an untargeted session keeps its own title")
        #expect(rows.first { $0.id == second.id }?.title == "second intent")
    }
}

