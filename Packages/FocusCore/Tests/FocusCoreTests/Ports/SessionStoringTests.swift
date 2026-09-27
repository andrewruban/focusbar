import Testing
import Foundation // UUID, for the explicit updateSessionTitle conformance below
@testable import FocusCore

/// Compile-time contract test (T4): a minimal in-memory conformance proves the protocol's shape
/// is usable end to end with only FocusCore domain types — no SwiftData, no Foundation
/// persistence types in the signature.
@Suite("SessionStoring port")
struct SessionStoringTests {

    actor InMemorySessionStoring: SessionStoring {
        /// Explicit no-op (review round 4, R4-F3): the protocol no longer provides a default,
        /// because that default silently won dispatch over `SessionStore`'s real implementation and
        /// made AC-14's persisted intent a no-op in production. A double that genuinely does not
        /// care about title writes says so here, in one line, where it is visible.
        func updateSessionTitle(_ title: String, for sessionID: UUID) async throws {}

        private var snapshot: Snapshot?
        private var history: [FocusSession] = []
        private var pending: Set<PendingNotice> = []
        private var damaged = false

        func loadLiveSnapshot() throws -> Snapshot? { snapshot }
        func saveLiveSnapshot(_ snapshot: Snapshot, markingPending notice: PendingNotice?) throws {
            self.snapshot = snapshot
            if let notice { pending.insert(notice) }
        }
        func recordCompletedFocus(
            _ session: FocusSession,
            advancingTo snapshot: Snapshot,
            markingPending notice: PendingNotice?
        ) throws {
            history.append(session)
            self.snapshot = snapshot
            if let notice { pending.insert(notice) }
        }
        func loadHistory() throws -> HistoryLoadResult { HistoryLoadResult(sessions: history, hadDamagedRecords: damaged) }
        func setNoticePending(_ notice: PendingNotice, _ isPending: Bool) throws {
            if isPending { pending.insert(notice) } else { pending.remove(notice) }
        }
        func pendingNotices() throws -> Set<PendingNotice> { pending }
    }

    @Test("a conforming store round-trips a snapshot")
    func snapshotRoundTrip() async throws {
        let store = InMemorySessionStoring()
        #expect(try await store.loadLiveSnapshot() == nil)
        let snap = makeSnapshot()
        try await store.saveLiveSnapshot(snap)
        #expect(try await store.loadLiveSnapshot() == snap)
    }

    @Test("recordCompletedFocus advances both the history and the snapshot")
    func recordAdvances() async throws {
        let store = InMemorySessionStoring()
        let session = makeFocusSession()
        let snap = makeSnapshot(state: .idle)
        try await store.recordCompletedFocus(session, advancingTo: snap)
        let history = try await store.loadHistory()
        #expect(history.sessions == [session])
        #expect(try await store.loadLiveSnapshot() == snap)
    }

    @Test("notice flags are independently settable and queryable")
    func noticeFlags() async throws {
        let store = InMemorySessionStoring()
        try await store.setNoticePending(.restoreBanner, true)
        try await store.setNoticePending(.writeFailure, true)
        let pending = try await store.pendingNotices()
        #expect(pending == [.restoreBanner, .writeFailure])
    }

    /// AC-10/AC-11 (review round 17, stage-2): `PendingNotice.isDurable` is the one place a
    /// caller (`SessionPersistenceCoordinator.queueNotice`) can tell, WITHOUT calling
    /// `setNoticePending` and reading its non-throwing return as proof, whether a conformer is
    /// actually expected to persist a given notice. Pinned exhaustively — a new case added without
    /// updating this switch fails to compile, not silently defaults to one class or the other.
    @Test("exactly the four session/history notices are durable; the rest (settings-presets + session-flow) are memory-only")
    func isDurableClassifiesEveryCase() {
        let durable: Set<PendingNotice> = [.restoreBanner, .unrestorableState, .damagedHistory, .writeFailure]
        let memoryOnly: Set<PendingNotice> = [
            .settingsWriteFailure, .corruptedSettings, .settingsUnreadable, .historyUnavailable,
            .enrichmentWriteFailure,
        ]
        #expect(durable.union(memoryOnly) == Set(PendingNotice.allCases), "sanity: every case must be classified as exactly one or the other")
        for notice in durable {
            #expect(notice.isDurable, "\(notice) must be durable")
        }
        for notice in memoryOnly {
            #expect(!notice.isDurable, "\(notice) must be memory-only")
        }
    }

    @Test("a notice passed to a write is set by that same write (ADR-0005)")
    func writeCarriesNotice() async throws {
        let store = InMemorySessionStoring()
        try await store.saveLiveSnapshot(makeSnapshot(), markingPending: .restoreBanner)
        #expect(try await store.pendingNotices() == [.restoreBanner])

        let store2 = InMemorySessionStoring()
        try await store2.recordCompletedFocus(makeFocusSession(), advancingTo: makeSnapshot(),
                                              markingPending: .restoreBanner)
        #expect(try await store2.pendingNotices() == [.restoreBanner])
    }
}
