import Foundation
import Testing
import SwiftData
@testable import FocusData

/// app-chrome-settings T1 (ADR-0002): `LocalDataStore` counts and removes every stored kind of the
/// current schema in one save. Every test runs against a REAL on-disk store, because the properties
/// under test — nothing left, nothing removed on failure — are properties of what reaches the file,
/// and an in-memory container would measure the wrong thing (the `makeStoreContainer(at:)` lesson).
@Suite("LocalDataStore — counts and one-transaction removal (app-chrome-settings T1)", .serialized)
struct LocalDataStoreTests {

    @Test("removeAllLocalData leaves no row of any kind of the current schema")
    func removesEveryKind() async throws {
        try await withSeededStore { url, container in
            // Every kind of the current schema holds a row before the removal. Without this, a kind
            // added to the schema but not to `seedEveryKind` would read zero afterwards and pass —
            // "removed" and "never there" look alike (review 2026-12-19, finding 7).
            let seeded = try rowCounts(in: container)
            #expect(seeded.count == currentSchemaModels.count)
            #expect(seeded.values.allSatisfy { $0 >= 1 }, "a kind the seed does not cover: \(seeded)")

            let store = LocalDataStore(container: container)
            try await store.removeAllLocalData()

            // Re-opened from the file, not through the store under test, so a removal that only
            // reached a context's memory cannot pass.
            let reopened = try makeStoreContainer(at: url)
            let remaining = try rowCounts(in: reopened)
            #expect(remaining.values.allSatisfy { $0 == 0 }, "rows left after a reset: \(remaining)")
            // The test enumerates the same list the store does, so a kind added to the current
            // schema is counted here and must be removed there (spec §6, "Reset completeness").
            #expect(remaining.count == currentSchemaModels.count)
        }
    }

    @Test("localDataCounts reports sessions, notes and recent task names, zeros included")
    func countsMatchTheSeed() async throws {
        try await withSeededStore(sessions: 3, notes: 2, recentTasks: 4) { _, container in
            let counts = try await LocalDataStore(container: container).localDataCounts()
            #expect(counts == LocalDataCounts(sessions: 3, notes: 2, recentTaskNames: 4))
        }
        let dir = try makeScratchDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let empty = try makeStoreContainer(at: dir.appendingPathComponent("store.sqlite"))
        let counts = try await LocalDataStore(container: empty).localDataCounts()
        #expect(counts == LocalDataCounts(sessions: 0, notes: 0, recentTaskNames: 0))
    }

    @Test("a removal whose save fails removes nothing")
    func failedSaveRemovesNothing() async throws {
        try await withSeededStore { url, container in
            // The nearest failure that can be induced on disk: every deletion is staged in the
            // context, then the save is made to throw. If the platform's per-type delete wrote to
            // the file at once instead of at the save (ADR-0002, Neutral), rows would be missing
            // here even though no save ever ran.
            let store = LocalDataStore(container: container, failBeforeSave: true)
            await #expect(throws: (any Error).self) { try await store.removeAllLocalData() }

            let reopened = try makeStoreContainer(at: url)
            let remaining = try rowCounts(in: reopened)
            #expect(remaining.values.allSatisfy { $0 > 0 }, "rows removed by a failed reset: \(remaining)")
        }
    }

    // MARK: Fixtures

    /// The current schema's kinds, read from the migration plan exactly as the store reads them.
    private var currentSchemaModels: [any PersistentModel.Type] {
        SessionSchemaMigrationPlan.schemas.last!.models
    }

    private func rowCounts(in container: ModelContainer) throws -> [String: Int] {
        let context = ModelContext(container)
        var result: [String: Int] = [:]
        for type in currentSchemaModels {
            result[String(describing: type)] = try count(type, in: context)
        }
        return result
    }

    private func count<T: PersistentModel>(_ type: T.Type, in context: ModelContext) throws -> Int {
        try context.fetchCount(FetchDescriptor<T>())
    }

    private func makeScratchDirectory() throws -> URL {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("focusbar-reset-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// An on-disk store holding at least one row of every kind of the current schema.
    private func withSeededStore(
        sessions: Int = 2, notes: Int = 1, recentTasks: Int = 1,
        _ body: (URL, ModelContainer) async throws -> Void
    ) async throws {
        let dir = try makeScratchDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("store.sqlite")
        let container = try makeStoreContainer(at: url)
        try seedEveryKind(container, sessions: sessions, notes: notes, recentTasks: recentTasks)
        try await body(url, container)
    }
}

/// One or more rows of every kind in `SchemaV4`. A kind added in a later schema must be added here
/// too, or `removesEveryKind` fails on its check that every kind held a row before the removal.
func seedEveryKind(_ container: ModelContainer, sessions: Int, notes: Int, recentTasks: Int) throws {
    let context = ModelContext(container)
    var ids: [UUID] = []
    for i in 0..<sessions {
        let id = UUID()
        ids.append(id)
        context.insert(makeStoredFocusSession(id: id, title: "task \(i)",
                                              completedAt: Date(timeIntervalSince1970: 1_700_000_000 + Double(i) * 60)))
    }
    for i in 0..<notes {
        context.insert(StoredSessionNote(id: ids.indices.contains(i) ? ids[i] : UUID(), noteText: "note \(i)"))
    }
    for i in 0..<recentTasks {
        context.insert(StoredRecentTask(name: "task \(i)", lastUsedAt: Date(timeIntervalSince1970: 1_700_000_000 + Double(i))))
    }
    context.insert(StoredLiveSnapshot(schemaVersion: 1, snapshotData: Data([1, 2, 3])))
    context.insert(makeStoredSettings())
    context.insert(StoredNotificationSoundPreference(soundMuted: true))
    context.insert(makeStoredWorklogPreference(overtimeCountsAsFocus: false))
    try context.save()
}
