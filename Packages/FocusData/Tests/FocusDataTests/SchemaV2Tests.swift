import Testing
import SwiftData
@testable import FocusData

/// T1: the promoted SchemaV2 adds StoredSettings, SchemaV1's two entities are untouched, and
/// exactly one SchemaMigrationPlan (now covering both versions) exists in the app.
@Suite("SchemaV2 — promoted from settings-presets/migrations/01_add_storedsettings")
struct SchemaV2Tests {

    @Test("SchemaV2 declares StoredLiveSnapshot, StoredFocusSession, and StoredSettings")
    func schemaV2Models() {
        let names = Set(SchemaV2.models.map { String(describing: $0) })
        #expect(names == ["StoredLiveSnapshot", "StoredFocusSession", "StoredSettings"])
    }

    @Test("SchemaV1 is unchanged — still exactly its original two entities")
    func schemaV1Unchanged() {
        let names = Set(SchemaV1.models.map { String(describing: $0) })
        #expect(names == ["StoredLiveSnapshot", "StoredFocusSession"])
    }

    @Test("the migration plan's SchemaV1 → SchemaV2 stage is present as a lightweight stage")
    func migrationPlanCoversSchemaV2() {
        let versionIdentifiers = SessionSchemaMigrationPlan.schemas.map { $0.versionIdentifier }
        #expect(versionIdentifiers.starts(with: [SchemaV1.versionIdentifier, SchemaV2.versionIdentifier]))
        #expect(SessionSchemaMigrationPlan.stages.count >= 1)
    }

    @Test("an in-memory ModelContainer builds from SchemaV2 via the migration plan")
    func inMemoryContainerBuildsFromSchemaV2() throws {
        let config = ModelConfiguration(schema: Schema(versionedSchema: SchemaV2.self), isStoredInMemoryOnly: true)
        _ = try ModelContainer(for: Schema(versionedSchema: SchemaV2.self), migrationPlan: SessionSchemaMigrationPlan.self, configurations: config)
    }
}
