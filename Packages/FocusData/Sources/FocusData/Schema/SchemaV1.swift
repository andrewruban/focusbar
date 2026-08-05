import SwiftData

/// The feature's first and only schema version — there is nothing to migrate FROM. Promoted
/// verbatim from docs/features/session-persistence/migrations/01_create_schemav1.up.swift (T2).
public enum SchemaV1: VersionedSchema {
    public static var versionIdentifier: Schema.Version { Schema.Version(1, 0, 0) }
    public static var models: [any PersistentModel.Type] {
        [StoredLiveSnapshot.self, StoredFocusSession.self]
    }
}

/// The migration plan. SchemaV1 is the first version, so the stage list is empty. A future
/// SchemaV2 adds itself here as a new stage; SchemaV1 is never edited in place
/// (docs/adr/0003, sad.md §8).
public enum SessionSchemaMigrationPlan: SchemaMigrationPlan {
    public static var schemas: [any VersionedSchema.Type] { [SchemaV1.self] }
    public static var stages: [MigrationStage] { [] }
}
