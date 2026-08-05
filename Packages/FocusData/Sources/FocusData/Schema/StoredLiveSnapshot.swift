import Foundation
import SwiftData

/// Fixed identity for the live-snapshot singleton row (sad.md §8: "at most one row ever").
public enum SessionStoreIdentifiers {
    /// The one and only StoredLiveSnapshot row. Never generated, never a second value — every
    /// write is an upsert onto this id. This constant is what makes AC-07 ("at most one live
    /// snapshot is ever retained") true; SwiftData has no native singleton-table constraint.
    public static let liveSnapshot = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
}

/// The live session, exactly one row. Promoted verbatim from
/// docs/features/session-persistence/migrations/01_create_schemav1.up.swift (T2).
@Model
public final class StoredLiveSnapshot {
    @Attribute(.unique) public var id: UUID
    public var schemaVersion: Int
    /// The whole `Snapshot` struct, JSON-encoded. Decode failure IS the AC-05 corruption signal —
    /// no separate validity check is needed on top of this.
    public var snapshotData: Data

    // Pending notices (ADR-0005) — co-located with the snapshot row so each is set in the SAME
    // transaction as the event it describes (spec AC-01/05/05b/10).
    public var restoreBannerPending: Bool
    public var unrestorableStatePending: Bool
    public var damagedHistoryPending: Bool
    public var writeFailurePending: Bool

    public init(
        id: UUID = SessionStoreIdentifiers.liveSnapshot,
        schemaVersion: Int,
        snapshotData: Data,
        restoreBannerPending: Bool = false,
        unrestorableStatePending: Bool = false,
        damagedHistoryPending: Bool = false,
        writeFailurePending: Bool = false
    ) {
        self.id = id
        self.schemaVersion = schemaVersion
        self.snapshotData = snapshotData
        self.restoreBannerPending = restoreBannerPending
        self.unrestorableStatePending = unrestorableStatePending
        self.damagedHistoryPending = damagedHistoryPending
        self.writeFailurePending = writeFailurePending
    }

    /// The notice flags and the snapshot share one row, so a notice can be pending before any
    /// session has ever been stored. That case is represented by an **empty payload** — it means
    /// "this row exists to carry notice flags", NOT "the stored snapshot is corrupt". Conflating
    /// the two made a fresh store tell the Engineer their previous session couldn't be restored
    /// (review 2026-08-05, F05).
    public var carriesSnapshot: Bool { !snapshotData.isEmpty }

    /// A row that holds notice flags only — no session stored yet.
    static func noticeOnly() -> StoredLiveSnapshot {
        StoredLiveSnapshot(schemaVersion: 0, snapshotData: Data())
    }
}
