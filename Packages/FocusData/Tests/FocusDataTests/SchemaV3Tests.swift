import Foundation
import Testing
import SwiftData
@testable import FocusData

/// T1: the promoted SchemaV3 adds StoredSessionNote, StoredRecentTask, and
/// StoredNotificationSoundPreference; SchemaV1/V2 are untouched, and exactly one
/// SchemaMigrationPlan (now covering all three versions) exists in the app.
@Suite("SchemaV3 — promoted from session-flow/migrations/01_add_sessionenrichment")
struct SchemaV3Tests {

    @Test("SchemaV3 declares all six models, including the three new enrichment tables")
    func schemaV3Models() {
        let names = Set(SchemaV3.models.map { String(describing: $0) })
        #expect(names == [
            "StoredLiveSnapshot", "StoredFocusSession", "StoredSettings",
            "StoredSessionNote", "StoredRecentTask", "StoredNotificationSoundPreference",
        ])
    }

    @Test("SchemaV2 is unchanged — still exactly its original three entities")
    func schemaV2Unchanged() {
        let names = Set(SchemaV2.models.map { String(describing: $0) })
        #expect(names == ["StoredLiveSnapshot", "StoredFocusSession", "StoredSettings"])
    }

    /// Was an exact match on three versions and two stages until today-worklog's SchemaV4 extended
    /// the plan. What this suite still owns is that the first three versions stay in order at the
    /// front; the plan's exact current shape is pinned by
    /// `SchemaV4Tests.migrationPlanEndsAtSchemaV4`.
    @Test("the migration plan still begins with the first three schema versions, in order")
    func migrationPlanCoversAllVersions() {
        let versionIdentifiers = SessionSchemaMigrationPlan.schemas.map { $0.versionIdentifier }
        #expect(Array(versionIdentifiers.prefix(3)) == [
            SchemaV1.versionIdentifier, SchemaV2.versionIdentifier, SchemaV3.versionIdentifier,
        ])
        #expect(SessionSchemaMigrationPlan.stages.count >= 2)
    }

    @Test("an in-memory ModelContainer builds from SchemaV3 via the migration plan")
    func inMemoryContainerBuildsFromSchemaV3() throws {
        let config = ModelConfiguration(schema: Schema(versionedSchema: SchemaV3.self), isStoredInMemoryOnly: true)
        _ = try ModelContainer(for: Schema(versionedSchema: SchemaV3.self), migrationPlan: SessionSchemaMigrationPlan.self, configurations: config)
    }

    @Test("a SchemaV2 store migrates cleanly to SchemaV3 on disk")
    func migratesFromExistingSchemaV2Store() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).store")
        defer { try? FileManager.default.removeItem(at: url) }

        let v2Config = ModelConfiguration(schema: Schema(versionedSchema: SchemaV2.self), url: url)
        do {
            let container = try ModelContainer(for: Schema(versionedSchema: SchemaV2.self), migrationPlan: SessionSchemaMigrationPlan.self, configurations: v2Config)
            let context = ModelContext(container)
            context.insert(StoredSettings(focusSeconds: 1500, shortBreakSeconds: 300, longBreakSeconds: 900, focusesBeforeLongBreak: 4, overtimeEnabled: false, autoStartEnabled: false))
            try context.save()
        }

        let v3Config = ModelConfiguration(schema: Schema(versionedSchema: SchemaV3.self), url: url)
        let migrated = try ModelContainer(for: Schema(versionedSchema: SchemaV3.self), migrationPlan: SessionSchemaMigrationPlan.self, configurations: v3Config)
        let migratedContext = ModelContext(migrated)
        let settings = try migratedContext.fetch(FetchDescriptor<StoredSettings>())
        #expect(settings.count == 1)
    }
}
