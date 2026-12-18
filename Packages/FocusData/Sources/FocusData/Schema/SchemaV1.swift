import SwiftData

/// The feature's first and only schema version — there is nothing to migrate FROM. Promoted
/// verbatim from docs/features/session-persistence/migrations/01_create_schemav1.up.swift (T2).
public enum SchemaV1: VersionedSchema {
    public static var versionIdentifier: Schema.Version { Schema.Version(1, 0, 0) }
    public static var models: [any PersistentModel.Type] {
        [StoredLiveSnapshot.self, StoredFocusSession.self]
    }
}

/// The migration plan. Promoted from docs/features/settings-presets/migrations/
/// 01_add_storedsettings.up.swift (T1), extended by
/// docs/features/session-flow/migrations/01_add_sessionenrichment.up.swift (T1) with the
/// SchemaV2 → SchemaV3 stage, and by
/// docs/features/today-worklog/migrations/01_add_worklogpreference.up.swift (T1) with the
/// SchemaV3 → SchemaV4 stage — purely additive every time (SchemaV2: one new `StoredSettings`
/// entity; SchemaV3: three new enrichment entities; SchemaV4: one new `StoredWorklogPreference`
/// entity), so all three stages are `.lightweight`. No earlier schema is ever edited in place
/// (docs/adr/0003, sad.md §8); `SchemaV4Tests` opens a SchemaV3 store through this plan and
/// compares every pre-existing row.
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
