import Foundation
import Testing
import SwiftData
@testable import FocusData

/// first-run-onboarding T1 (ADR-0001): `LocalDataStore.holdsAnyRecord()` — whether the store holds a
/// row of any kind of the current schema other than the live snapshot. The live snapshot is left out
/// because every quit writes an idle one (`flushBeforeExit`), so it is bookkeeping, not a trace of
/// the Engineer (spec AC-06). Real on-disk stores, for the reason `LocalDataStoreTests` gives.
@Suite("LocalDataStore — whether any record is held (first-run-onboarding T1)", .serialized)
struct LocalDataRecordReadTests {

    @Test("an empty store, and one holding only the live snapshot, hold no record")
    func emptyAndSnapshotOnlyHoldNothing() async throws {
        try await withStore { container in
            #expect(try await LocalDataStore(container: container).holdsAnyRecord() == false)

            let context = ModelContext(container)
            context.insert(StoredLiveSnapshot(schemaVersion: 1, snapshotData: Data([1, 2, 3])))
            try context.save()
            #expect(try await LocalDataStore(container: container).holdsAnyRecord() == false,
                    "the idle snapshot every quit writes must not count as the Engineer's data")
        }
    }

    @Test("one row of any other kind of the current schema is a record, each kind alone")
    func everyOtherKindCounts() async throws {
        // The kinds seeded below must be exactly the current schema less the live snapshot, so a
        // kind added by a later schema stage fails here until it is seeded — and, since the store
        // reads the same list, is counted there without that file changing.
        let seeded = Set(Self.seeders.map(\.kind))
        let expected = Set(SessionSchemaMigrationPlan.schemas.last!.models
            .map { String(describing: $0) }
            .filter { $0 != String(describing: StoredLiveSnapshot.self) })
        #expect(seeded == expected, "seeders out of step with the schema: \(seeded.symmetricDifference(expected))")

        for seeder in Self.seeders {
            try await withStore { container in
                let context = ModelContext(container)
                // A snapshot alongside, as a real store would have after any quit.
                context.insert(StoredLiveSnapshot(schemaVersion: 1, snapshotData: Data([1])))
                seeder.insert(context)
                try context.save()
                #expect(try await LocalDataStore(container: container).holdsAnyRecord(),
                        "\(seeder.kind) alone was not counted")
            }
        }
    }

    // MARK: Fixtures

    private struct Seeder {
        let kind: String
        let insert: (ModelContext) -> Void
    }

    private static var seeders: [Seeder] { [
        Seeder(kind: String(describing: StoredFocusSession.self)) {
            $0.insert(makeStoredFocusSession(id: UUID(), title: "task", completedAt: Date(timeIntervalSince1970: 1_700_000_000)))
        },
        Seeder(kind: String(describing: StoredSettings.self)) { $0.insert(makeStoredSettings()) },
        Seeder(kind: String(describing: StoredSessionNote.self)) {
            $0.insert(StoredSessionNote(id: UUID(), noteText: "note"))
        },
        Seeder(kind: String(describing: StoredRecentTask.self)) {
            $0.insert(StoredRecentTask(name: "task", lastUsedAt: Date(timeIntervalSince1970: 1_700_000_000)))
        },
        Seeder(kind: String(describing: StoredNotificationSoundPreference.self)) {
            // The default value: a preference saved back to its default still counts (spec AC-06).
            $0.insert(StoredNotificationSoundPreference(soundMuted: false))
        },
        Seeder(kind: String(describing: StoredWorklogPreference.self)) {
            $0.insert(makeStoredWorklogPreference(overtimeCountsAsFocus: true))
        },
    ] }

    private func withStore(_ body: (ModelContainer) async throws -> Void) async throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("focusbar-record-read-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try await body(try makeStoreContainer(at: dir.appendingPathComponent("store.sqlite")))
    }
}
