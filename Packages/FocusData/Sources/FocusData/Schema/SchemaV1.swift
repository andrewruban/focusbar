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
/// 01_add_storedsettings.up.swift (T1) — the store's first schema change (SchemaV1 → SchemaV2,
/// purely additive: one new `StoredSettings` entity, zero property changes to either existing
/// model), so a single `.lightweight` stage is enough. SchemaV1 is never edited in place
/// (docs/adr/0003, sad.md §8).
public enum SessionSchemaMigrationPlan: SchemaMigrationPlan {
    public static var schemas: [any VersionedSchema.Type] { [SchemaV1.self, SchemaV2.self] }
    public static var stages: [MigrationStage] {
        [
            .lightweight(fromVersion: SchemaV1.self, toVersion: SchemaV2.self)
        ]
    }
}
