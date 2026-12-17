// STAGED — not yet in Packages/FocusData/Sources/FocusData/. `implement` promotes this file when
// the task that adds the preference's persistence runs: `WorklogStoreIdentifiers`,
// `StoredWorklogPreference` and `SchemaV4` move into a new
// `Packages/FocusData/Sources/FocusData/Schema/SchemaV4.swift`. The `SessionSchemaMigrationPlan`
// block below REPLACES the one declared in `Schema/SchemaV1.swift`. `SchemaV1`, `SchemaV2` and
// `SchemaV3`'s own enums, and every `@Model` type they list, are not touched — the versions share
// live model classes, which is safe only while no version edits an existing model in place.
// The two ports (`WorklogReading`, `WorklogPreferenceStoring`) and their adapter (`WorklogStore`)
// are not schema and are not sketched here — see sad.md §5 and adr/0001, adr/0004.
// See docs/features/today-worklog/data-model.md for the rationale, and
// 01_add_worklogpreference.down.md for why this pairs with a .down.md, not a .down.swift.

import Foundation
import SwiftData

// MARK: - Fixed identity for the worklog-preference singleton row

public enum WorklogStoreIdentifiers {
    /// The one and only `StoredWorklogPreference` row. Never generated, never a second value —
    /// every write is an upsert onto this id. Distinct from `SessionStoreIdentifiers`'s (…0001),
    /// `SettingsStoreIdentifiers`'s (…0002) and `SessionEnrichmentStoreIdentifiers`'s (…0003).
    public static let worklogPreference = UUID(uuidString: "00000000-0000-0000-0000-000000000004")!
}

// MARK: - StoredWorklogPreference (exactly one row — does overtime count as focus time)

/// Singleton, like `StoredNotificationSoundPreference`, and in its own table for the same reason
/// that one is: the value is never consulted by `TimerEngine`. A missing row reads as `true` at
/// the adapter (spec AC-14) — the default below only covers a row created without a value.
@Model
public final class StoredWorklogPreference {
    @Attribute(.unique) public var id: UUID
    public var overtimeCountsAsFocus: Bool

    public init(id: UUID = WorklogStoreIdentifiers.worklogPreference, overtimeCountsAsFocus: Bool = true) {
        self.id = id
        self.overtimeCountsAsFocus = overtimeCountsAsFocus
    }
}

// MARK: - SchemaV4

/// Purely additive — one wholly new `@Model` type, zero property changes to any existing model —
/// so the stage below is `.lightweight`, like the two before it.
public enum SchemaV4: VersionedSchema {
    public static var versionIdentifier: Schema.Version { Schema.Version(4, 0, 0) }
    public static var models: [any PersistentModel.Type] {
        [
            StoredLiveSnapshot.self, StoredFocusSession.self, StoredSettings.self,
            StoredSessionNote.self, StoredRecentTask.self, StoredNotificationSoundPreference.self,
            StoredWorklogPreference.self,
        ]
    }
}

// MARK: - Migration plan (replaces the block in Schema/SchemaV1.swift)

public enum SessionSchemaMigrationPlan: SchemaMigrationPlan {
    public static var schemas: [any VersionedSchema.Type] {
        [SchemaV1.self, SchemaV2.self, SchemaV3.self, SchemaV4.self]
    }
    public static var stages: [MigrationStage] {
        [
            .lightweight(fromVersion: SchemaV1.self, toVersion: SchemaV2.self),
            .lightweight(fromVersion: SchemaV2.self, toVersion: SchemaV3.self),
            .lightweight(fromVersion: SchemaV3.self, toVersion: SchemaV4.self),
        ]
    }
}
