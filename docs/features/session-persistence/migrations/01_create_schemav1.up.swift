// STAGED — not yet in Packages/FocusData/Sources/FocusData/. `implement` promotes this file
// verbatim (only the surrounding package/target wiring is new) when the T-task that builds
// FocusData actually runs. See docs/features/session-persistence/data-model.md for the rationale
// behind every field, and the _audit/ report for why this is a .swift pair, not .up.sql/.down.sql.

import Foundation
import SwiftData

// MARK: - Fixed identity for the live-snapshot singleton row (§8: "at most one row ever")

enum SessionStoreIdentifiers {
    /// The one and only StoredLiveSnapshot row. Never generated, never a second value — every
    /// write is an upsert onto this id. This constant is what makes AC-07 ("at most one live
    /// snapshot is ever retained") true; SwiftData has no native singleton-table constraint.
    static let liveSnapshot = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
}

// MARK: - StoredLiveSnapshot (exactly one row)

@Model
final class StoredLiveSnapshot {
    @Attribute(.unique) var id: UUID
    var schemaVersion: Int
    /// The whole `Snapshot` struct, JSON-encoded. Decode failure IS the AC-05 corruption signal —
    /// no separate validity check is needed on top of this.
    var snapshotData: Data

    // Pending notices (ADR-0005) — deliberately co-located with the snapshot row so each is set
    // in the SAME transaction as the event it describes (spec AC-01/05/05b/10).
    var restoreBannerPending: Bool
    var unrestorableStatePending: Bool
    var damagedHistoryPending: Bool
    var writeFailurePending: Bool

    init(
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
}

// MARK: - StoredFocusSession (append-only history)

@Model
final class StoredFocusSession {
    @Attribute(.unique) var id: UUID
    var plannedSeconds: Double
    var actualSeconds: Double
    var overtimeSeconds: Double
    /// Opaque plain text, ≤ 200 characters — enforced at input (the picker), not here; the repo's
    /// other storage has no CHECK constraints, so this column matches that convention.
    var title: String?
    /// App-stamped at write time. NOT part of the frozen `FocusSession` — the engine emits no
    /// completion timestamp. Unused by any AC this month; exists so Month 5's Today view needs no
    /// migration to add it later.
    var completedAt: Date

    init(
        id: UUID,
        plannedSeconds: Double,
        actualSeconds: Double,
        overtimeSeconds: Double,
        title: String?,
        completedAt: Date
    ) {
        self.id = id
        self.plannedSeconds = plannedSeconds
        self.actualSeconds = actualSeconds
        self.overtimeSeconds = overtimeSeconds
        self.title = title
        self.completedAt = completedAt
    }
}

// MARK: - SchemaV1

enum SchemaV1: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(1, 0, 0) }
    static var models: [any PersistentModel.Type] {
        [StoredLiveSnapshot.self, StoredFocusSession.self]
    }
}

/// The migration plan. SchemaV1 is the first version — there is nothing to migrate FROM, so the
/// stage list is empty. A future SchemaV2 adds itself here as a new stage; SchemaV1 is never
/// edited in place (docs/adr/0003, sad.md §8).
enum SessionSchemaMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [SchemaV1.self] }
    static var stages: [MigrationStage] { [] }
}
