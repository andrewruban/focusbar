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
    ///
    /// `markingPending` sets one notice flag **in the same commit** as the snapshot. That is
    /// ADR-0005's reason for keeping notices in the store rather than `UserDefaults`: a restore
    /// that advanced the snapshot and then wrote the banner separately could lose the banner to a
    /// hard kill landing between the two writes, leaving the session restored but unannounced
    /// (AC-01: the confirmation "is never discarded unseen"). Pass `nil` for a plain write.
    func saveLiveSnapshot(_ snapshot: Snapshot, markingPending notice: PendingNotice?) async throws

    /// Append a completed focus and advance the live snapshot past it, atomically — the one
    /// operation ADR-0002 relies on to make "exactly once" structural rather than earned by
    /// dedupe logic. `markingPending` joins that same commit, per `saveLiveSnapshot`.
    func recordCompletedFocus(
        _ session: FocusSession,
        advancingTo snapshot: Snapshot,
        markingPending notice: PendingNotice?
    ) async throws

    /// The completed-focus history, plus whether any row failed to decode (AC-05b) — a damaged
    /// row is excluded from `sessions`, never surfaced as a thrown error that would abort restore.
    func loadHistory() async throws -> HistoryLoadResult

    /// Set or clear one of the four pending-notice flags (ADR-0005).
    func setNoticePending(_ notice: PendingNotice, _ isPending: Bool) async throws

    /// The currently pending notices.
    func pendingNotices() async throws -> Set<PendingNotice>
}

public extension SessionStoring {
    /// The plain-write spelling — the common case, where no notice is owed.
    func saveLiveSnapshot(_ snapshot: Snapshot) async throws {
        try await saveLiveSnapshot(snapshot, markingPending: nil)
    }

    /// The plain-record spelling — the common case, where no notice is owed.
    func recordCompletedFocus(_ session: FocusSession, advancingTo snapshot: Snapshot) async throws {
        try await recordCompletedFocus(session, advancingTo: snapshot, markingPending: nil)
    }
}

/// The four notice kinds a `SessionPersistenceCoordinator` can queue (ADR-0005, spec
/// AC-01/05/05b/10). Queued, not timed — each waits for the next popover open.
public enum PendingNotice: Sendable, Hashable, CaseIterable {
    case restoreBanner
    case unrestorableState
    case damagedHistory
    case writeFailure
    /// settings-presets T6, AC-10 (settings variant): a settings write that could not be made
    /// durable — distinct from `writeFailure` (the session one) so a broken settings write is
    /// never read as, and never masks, a session-loss warning.
    case settingsWriteFailure
    /// settings-presets T7, AC-04b: a stored rhythm read back at launch had one or more fields
    /// fail the same floor rule the settings window enforces on input — falls back to Deep Work's
    /// number for just those fields, and this notice says so. Distinct from `unrestorableState`
    /// (a whole *session* reset), since only part of the rhythm was unusable, never all of it.
    case corruptedSettings
    /// settings-presets T8, AC-11 (misattribution fix): the stored history could not be opened or
    /// brought up to date on launch (an unopenable on-disk container, or a migration that failed
    /// or overran its budget), and has NOT been discarded — the app fell back to an in-memory
    /// store for this launch only. Replaces the pre-existing misattribution that reused
    /// `writeFailure`'s "current session may not be saved" text for this case, which is a
    /// different failure with a different truth (spec §1: "the gap is misattribution, not
    /// silence").
    case historyUnavailable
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
