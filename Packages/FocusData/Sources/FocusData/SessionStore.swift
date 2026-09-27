import Foundation
import SwiftData
import FocusCore

/// Thrown by `SessionStore` when the retained live snapshot's bytes cannot be decoded as a
/// `Snapshot` — the AC-05 corruption signal. A schema-version mismatch in an otherwise-decodable
/// snapshot is NOT thrown here; that is the engine's own validity gate, applied inside
/// `reconcile` once the coordinator hands it the decoded value.
public enum SessionStoreError: Error, Equatable {
    case unreadableSnapshot
}

/// The `SessionStoring` implementation (ADR-0002/0003). Owns its own `ModelContext` per
/// operation and is not `@MainActor` — callers (`SessionPersistenceCoordinator`) already run off
/// the main actor when awaiting these calls, meeting the ≤ 50 ms budget T3 measured.
public actor SessionStore: SessionStoring {
    private let container: ModelContainer

    public init(container: ModelContainer) {
        self.container = container
    }

    public func loadLiveSnapshot() throws -> Snapshot? {
        let context = ModelContext(container)
        guard let row = try fetchSnapshotRow(in: context) else { return nil }
        // A notice-only row means no session was ever stored — the same "fresh install" outcome as
        // no row at all, and emphatically NOT the AC-05 corruption signal (review F05).
        guard row.carriesSnapshot else { return nil }
        do {
            return try JSONDecoder().decode(Snapshot.self, from: row.snapshotData)
        } catch {
            throw SessionStoreError.unreadableSnapshot
        }
    }

    public func saveLiveSnapshot(_ snapshot: Snapshot, markingPending notice: PendingNotice?) throws {
        let context = ModelContext(container)
        let row = try upsertSnapshotRow(snapshot, in: context)
        if let notice { Self.apply(notice, true, to: row) }
        try context.save()
    }

    public func recordCompletedFocus(
        _ session: FocusSession,
        advancingTo snapshot: Snapshot,
        markingPending notice: PendingNotice?
    ) throws {
        let context = ModelContext(container)
        let record = StoredFocusSession(
            id: session.id,
            plannedSeconds: session.planned.asSeconds,
            actualSeconds: session.actual.asSeconds,
            overtimeSeconds: session.overtime.asSeconds,
            title: session.title,
            completedAt: Date()
        )
        context.insert(record)
        let row = try upsertSnapshotRow(snapshot, in: context)
        if let notice { Self.apply(notice, true, to: row) }
        // One save() — the atomic unit ADR-0002 relies on. Either both the record and the
        // snapshot advance land (together with any notice ADR-0005 wants announced alongside
        // them), or (if this throws / the process dies first) none of it does.
        try context.save()
    }

    /// See `SessionStoring.updateSessionTitle`'s own doc for why this exists (review round 2,
    /// R2-F3) — a narrow, additional write against the ALREADY-recorded row, never an insert; a
    /// `sessionID` with no matching row (the write raced ahead of, or never reached, this session's
    /// own `recordCompletedFocus`) is a silent no-op, matching this port's other "nothing to do"
    /// conventions (e.g. `removeTaskName` on a name with no row).
    public func updateSessionTitle(_ title: String, for sessionID: UUID) throws {
        let context = ModelContext(container)
        let descriptor = FetchDescriptor<StoredFocusSession>(predicate: #Predicate { $0.id == sessionID })
        guard let row = try context.fetch(descriptor).first else { return }
        row.title = title
        try context.save()
    }

    public func loadHistory() throws -> HistoryLoadResult {
        let context = ModelContext(container)
        // Oldest-first (session-flow, AC-12: "the oldest unnoted focus" — the post-session note
        // prompt needs this ordering and `FocusSession` itself carries no timestamp to re-derive it
        // from; `completedAt` only exists on the stored row). No prior caller depended on a
        // different order — SwiftData's own default is unspecified, not documented insertion order.
        var descriptor = FetchDescriptor<StoredFocusSession>()
        descriptor.sortBy = [SortDescriptor(\.completedAt, order: .forward)]
        let rows = try context.fetch(descriptor)
        var sessions: [FocusSession] = []
        var damaged = false
        for row in rows {
            if let session = row.asDomainRecord() {
                sessions.append(session)
            } else {
                damaged = true
            }
        }
        return HistoryLoadResult(sessions: sessions, hadDamagedRecords: damaged)
    }

    public func setNoticePending(_ notice: PendingNotice, _ isPending: Bool) throws {
        // The memory-only notices (settings-presets' T6/T7/T8, plus session-flow's
        // `.enrichmentWriteFailure`, review round 2 R2-F15 — the exact count lives at
        // `PendingNotice.isDurable`'s own doc, not re-stated here, so this comment can't drift again)
        // carry no column on this row and must never touch the store — `dismissNotice`'s blanket
        // `store.setNoticePending(notice, false)` call passes whatever `pendingNotice` currently is,
        // which CAN be one of these (a false comment here once claimed the opposite, review
        // 2026-08-22, F15). Without this early return, dismissing one of them on a fresh install
        // inserted a spurious notice-only row for a flag `apply(_:_:to:)` below then silently drops.
        // `!notice.isDurable`, not a second independent enumeration of the memory-only set (review
        // round 17, stage-2) — `PendingNotice.isDurable` is the one place this class is named.
        guard notice.isDurable else { return }
        let context = ModelContext(container)
        let row = try fetchSnapshotRow(in: context) ?? {
            // No session stored yet — carry the flag on a notice-only row (empty payload), which
            // `loadLiveSnapshot` reads as "nothing stored" rather than "corrupt" (F05).
            let fresh = StoredLiveSnapshot.noticeOnly()
            context.insert(fresh)
            return fresh
        }()
        Self.apply(notice, isPending, to: row)
        try context.save()
    }

    public func pendingNotices() throws -> Set<PendingNotice> {
        let context = ModelContext(container)
        guard let row = try fetchSnapshotRow(in: context) else { return [] }
        var notices: Set<PendingNotice> = []
        if row.restoreBannerPending { notices.insert(.restoreBanner) }
        if row.unrestorableStatePending { notices.insert(.unrestorableState) }
        if row.damagedHistoryPending { notices.insert(.damagedHistory) }
        if row.writeFailurePending { notices.insert(.writeFailure) }
        return notices
    }

    // MARK: Private

    private func fetchSnapshotRow(in context: ModelContext) throws -> StoredLiveSnapshot? {
        let id = SessionStoreIdentifiers.liveSnapshot
        let descriptor = FetchDescriptor<StoredLiveSnapshot>(predicate: #Predicate { $0.id == id })
        return try context.fetch(descriptor).first
    }

    /// Upsert onto the fixed singleton id — never inserts a second row (AC-07). The notice flags
    /// on an existing row are preserved; only the snapshot payload fields are overwritten.
    /// Returns the row so a caller can set a notice flag on it *within the same transaction*.
    @discardableResult
    private func upsertSnapshotRow(_ snapshot: Snapshot, in context: ModelContext) throws -> StoredLiveSnapshot {
        let data = try JSONEncoder().encode(snapshot)
        if let existing = try fetchSnapshotRow(in: context) {
            existing.schemaVersion = snapshot.schemaVersion
            existing.snapshotData = data
            return existing
        }
        let fresh = StoredLiveSnapshot(schemaVersion: snapshot.schemaVersion, snapshotData: data)
        context.insert(fresh)
        return fresh
    }

    /// The one place a notice kind maps to its column.
    private static func apply(_ notice: PendingNotice, _ isPending: Bool, to row: StoredLiveSnapshot) {
        switch notice {
        case .restoreBanner: row.restoreBannerPending = isPending
        case .unrestorableState: row.unrestorableStatePending = isPending
        case .damagedHistory: row.damagedHistoryPending = isPending
        case .writeFailure: row.writeFailurePending = isPending
        case .settingsWriteFailure, .corruptedSettings, .settingsUnreadable:
            // Never reaches here in practice: `setNoticePending` above early-returns before
            // calling this for these (they carry no column on this row, data-model.md) — but
            // `dismissNotice`'s blanket clear DOES pass them to `setNoticePending` (review
            // 2026-08-22, F15 — a prior version of this comment claimed it never did). This `break`
            // is a defensive backstop, not evidence the case is unreachable.
            break
        case .historyUnavailable, .enrichmentWriteFailure:
            // Same shape: `setNoticePending` early-returns before this ever runs; kept as a
            // defensive backstop.
            break
        }
    }
}

extension Duration {
    /// Seconds as a `Double`, for the flat `StoredFocusSession` columns (data-model.md). Not
    /// public — an internal mapping detail of this adapter, not part of the domain.
    var asSeconds: Double {
        Double(components.seconds) + Double(components.attoseconds) / 1e18
    }
}

extension StoredFocusSession {
    /// Maps a stored row back to the domain `FocusSession` — or `nil` if the row violates a
    /// domain invariant the engine guarantees can never happen (AC-05b's damaged-row case: three
    /// non-negative durations; `actual == planned + overtime` on the overtime path, or
    /// `actual < planned && overtime == 0` on an early end). A row failing this check is treated
    /// as corrupted and excluded, never surfaced as a fetch-aborting error.
    func asDomainRecord() -> FocusSession? {
        guard plannedSeconds >= 0, actualSeconds >= 0, overtimeSeconds >= 0 else { return nil }
        let onOvertimePath = overtimeSeconds > 0
        let onEarlyEndPath = actualSeconds < plannedSeconds && overtimeSeconds == 0
        let onExactCompletion = actualSeconds == plannedSeconds && overtimeSeconds == 0
        guard onOvertimePath || onEarlyEndPath || onExactCompletion else { return nil }
        if onOvertimePath {
            guard abs(actualSeconds - (plannedSeconds + overtimeSeconds)) < 0.001 else { return nil }
        }
        // NOTE: title length is deliberately NOT checked here. Spec §6 puts the 200-char bound at
        // *input* ("enforced at input; never truncated at save"), and FocusPickerModel enforces it.
        // Treating an over-long title as corruption turned an input-validation miss into the loss
        // of a completed focus — the exact silent loss N1 forbids (review 2026-08-05, F01).
        return FocusSession(
            id: id,
            planned: .seconds(plannedSeconds),
            actual: .seconds(actualSeconds),
            overtime: .seconds(overtimeSeconds),
            title: title
        )
    }
}
