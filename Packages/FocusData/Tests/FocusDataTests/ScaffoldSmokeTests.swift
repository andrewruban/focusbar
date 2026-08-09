import Testing
import SwiftData
@testable import FocusData

/// The scaffold anchor (T2): SchemaV1 exists, declares exactly the two entities data-model.md
/// specifies, and an in-memory ModelContainer can actually be built from it. Everything else in
/// this package builds on this being true.
@Suite("Scaffold — SchemaV1")
struct ScaffoldSmokeTests {

    @Test("SchemaV1 declares StoredLiveSnapshot and StoredFocusSession, nothing else")
    func schemaModels() {
        let names = Set(SchemaV1.models.map { String(describing: $0) })
        #expect(names == ["StoredLiveSnapshot", "StoredFocusSession"])
    }

    @Test("an in-memory ModelContainer builds from SchemaV1 with no error")
    func inMemoryContainerBuilds() throws {
        let config = ModelConfiguration(schema: Schema(versionedSchema: SchemaV1.self), isStoredInMemoryOnly: true)
        _ = try ModelContainer(for: Schema(versionedSchema: SchemaV1.self), migrationPlan: SessionSchemaMigrationPlan.self, configurations: config)
    }
}
