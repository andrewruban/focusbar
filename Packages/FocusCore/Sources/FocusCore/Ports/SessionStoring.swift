import Foundation

/// The persistence port (sad.md §5, ADR-0002/0003). Mirrors the `Clock` port's shape: a protocol
/// here, an adapter (`FocusData`'s `SessionStore`) outside the core, constructor-injected at the
/// composition root. Only `FocusCore` domain types and primitives appear in the signature — no
/// SwiftData, no Foundation persistence types.
///
/// `recordCompletedFocus(_:advancingTo:)` is deliberately a single call, not two — splitting it
/// into a separate "append" and "advance" would reopen the race window ADR-0002 exists to close.
public protocol SessionStoring: Sendable {
    /// The retained live snapshot, or `nil` if none was ever stored (a fresh install — distinct
    /// from a stored-but-unreadable snapshot, which throws).
    func loadLiveSnapshot() async throws -> Snapshot?

    /// Upsert the live snapshot — a plain state-transition write. Never inserts a second row.
    func saveLiveSnapshot(_ snapshot: Snapshot) async throws

    /// Append a completed focus and advance the live snapshot past it, atomically — the one
    /// operation ADR-0002 relies on to make "exactly once" structural rather than earned by
    /// dedupe logic.
    func recordCompletedFocus(_ session: FocusSession, advancingTo snapshot: Snapshot) async throws

    /// The completed-focus history, plus whether any row failed to decode (AC-05b) — a damaged
    /// row is excluded from `sessions`, never surfaced as a thrown error that would abort restore.
    func loadHistory() async throws -> HistoryLoadResult

    /// Set or clear one of the four pending-notice flags (ADR-0005).
    func setNoticePending(_ notice: PendingNotice, _ isPending: Bool) async throws

    /// The currently pending notices.
    func pendingNotices() async throws -> Set<PendingNotice>
}

/// The four notice kinds a `SessionPersistenceCoordinator` can queue (ADR-0005, spec
/// AC-01/05/05b/10). Queued, not timed — each waits for the next popover open.
public enum PendingNotice: Sendable, Hashable, CaseIterable {
    case restoreBanner
    case unrestorableState
    case damagedHistory
    case writeFailure
}

/// The result of a history load: the readable records, plus whether at least one row was
/// excluded for failing to decode (AC-05b) — row-level isolation, never an all-or-nothing throw.
public struct HistoryLoadResult: Sendable, Equatable {
    public let sessions: [FocusSession]
    public let hadDamagedRecords: Bool

    public init(sessions: [FocusSession], hadDamagedRecords: Bool) {
        self.sessions = sessions
        self.hadDamagedRecords = hadDamagedRecords
    }
}
