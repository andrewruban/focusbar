import Testing
@testable import FocusCore

/// Compile-time contract test (T4): a minimal in-memory conformance proves the protocol's shape
/// is usable end to end with only FocusCore domain types — no SwiftData, no Foundation
/// persistence types in the signature.
@Suite("SessionStoring port")
struct SessionStoringTests {

    actor InMemorySessionStoring: SessionStoring {
        private var snapshot: Snapshot?
        private var history: [FocusSession] = []
        private var pending: Set<PendingNotice> = []
        private var damaged = false

        func loadLiveSnapshot() throws -> Snapshot? { snapshot }
        func saveLiveSnapshot(_ snapshot: Snapshot) throws { self.snapshot = snapshot }
        func recordCompletedFocus(_ session: FocusSession, advancingTo snapshot: Snapshot) throws {
            history.append(session)
            self.snapshot = snapshot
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
}
