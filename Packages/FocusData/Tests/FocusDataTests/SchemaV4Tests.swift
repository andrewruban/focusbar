import Foundation
import Testing
import SwiftData
@testable import FocusData

/// T1 (today-worklog, AC-16): SchemaV4 adds StoredWorklogPreference and nothing else. A store
/// written at SchemaV3 must reopen at SchemaV4 with every existing row intact.
@Suite("SchemaV4 — promoted from today-worklog/migrations/01_add_worklogpreference")
struct SchemaV4Tests {

    // Containers are built inline: the shared builders still target SchemaV3 until the
    // implementer moves them, and these tests must name each schema version explicitly anyway.
    private func makeContainer(at url: URL, schema versioned: any VersionedSchema.Type) throws -> ModelContainer {
        let schema = Schema(versionedSchema: versioned)
        return try ModelContainer(
            for: schema,
            migrationPlan: SessionSchemaMigrationPlan.self,
            configurations: ModelConfiguration(schema: schema, url: url)
        )
    }

    private func temporaryStoreURL() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).store")
    }

    @Test("a SchemaV3 store reopens at SchemaV4 with every pre-existing row unchanged")
    func migratesFromSchemaV3WithRowsIntact() throws {
        let url = temporaryStoreURL()
        defer { try? FileManager.default.removeItem(at: url) }

        let sessionID = UUID()
        let recentTaskID = UUID()
        let completedAt = Date(timeIntervalSince1970: 1_700_000_000)
        let lastUsedAt = Date(timeIntervalSince1970: 1_700_000_500)
        let snapshotData = Data("snapshot-bytes".utf8)

        do {
            let v3 = try makeContainer(at: url, schema: SchemaV3.self)
            let context = ModelContext(v3)
            context.insert(StoredFocusSession(
                id: sessionID, plannedSeconds: 1500, actualSeconds: 1400, overtimeSeconds: 12,
                title: "deep-work block", completedAt: completedAt
            ))
            context.insert(StoredSessionNote(id: sessionID, noteText: "shipped it"))
            context.insert(StoredRecentTask(id: recentTaskID, name: "write report", lastUsedAt: lastUsedAt))
            context.insert(StoredSettings(
                focusSeconds: 3000, shortBreakSeconds: 600, longBreakSeconds: 1800,
                focusesBeforeLongBreak: 3, overtimeEnabled: true, autoStartEnabled: false
            ))
            context.insert(StoredNotificationSoundPreference(soundMuted: true))
            context.insert(StoredLiveSnapshot(
                schemaVersion: 1, snapshotData: snapshotData, restoreBannerPending: true
            ))
            try context.save()
        }

        let v4 = try makeContainer(at: url, schema: SchemaV4.self)
        let context = ModelContext(v4)

        let sessions = try context.fetch(FetchDescriptor<StoredFocusSession>())
        #expect(sessions.count == 1)
        #expect(sessions.first?.id == sessionID)
        #expect(sessions.first?.plannedSeconds == 1500)
        #expect(sessions.first?.actualSeconds == 1400)
        #expect(sessions.first?.overtimeSeconds == 12)
        #expect(sessions.first?.title == "deep-work block")
        #expect(sessions.first?.completedAt == completedAt)

        let notes = try context.fetch(FetchDescriptor<StoredSessionNote>())
        #expect(notes.count == 1)
        #expect(notes.first?.id == sessionID)
        #expect(notes.first?.noteText == "shipped it")

        let tasks = try context.fetch(FetchDescriptor<StoredRecentTask>())
        #expect(tasks.count == 1)
        #expect(tasks.first?.id == recentTaskID)
        #expect(tasks.first?.name == "write report")
        #expect(tasks.first?.lastUsedAt == lastUsedAt)

        let settings = try context.fetch(FetchDescriptor<StoredSettings>())
        #expect(settings.count == 1)
        #expect(settings.first?.id == SettingsStoreIdentifiers.settings)
        #expect(settings.first?.focusSeconds == 3000)
        #expect(settings.first?.shortBreakSeconds == 600)
        #expect(settings.first?.longBreakSeconds == 1800)
        #expect(settings.first?.focusesBeforeLongBreak == 3)
        #expect(settings.first?.overtimeEnabled == true)
        #expect(settings.first?.autoStartEnabled == false)

        let sounds = try context.fetch(FetchDescriptor<StoredNotificationSoundPreference>())
        #expect(sounds.count == 1)
        #expect(sounds.first?.id == SessionEnrichmentStoreIdentifiers.notificationSoundPreference)
        #expect(sounds.first?.soundMuted == true)

        let snapshots = try context.fetch(FetchDescriptor<StoredLiveSnapshot>())
        #expect(snapshots.count == 1)
        #expect(snapshots.first?.id == SessionStoreIdentifiers.liveSnapshot)
        #expect(snapshots.first?.schemaVersion == 1)
        #expect(snapshots.first?.snapshotData == snapshotData)
        #expect(snapshots.first?.restoreBannerPending == true)
        #expect(snapshots.first?.unrestorableStatePending == false)

        let preferences = try context.fetch(FetchDescriptor<StoredWorklogPreference>())
        #expect(preferences.isEmpty)
    }

    @Test("SchemaV4 declares SchemaV3's models plus StoredWorklogPreference, at version 4.0.0")
    func schemaV4Models() {
        let v3 = SchemaV3.models.map { ObjectIdentifier($0) }
        let v4 = SchemaV4.models.map { ObjectIdentifier($0) }
        #expect(Set(v4) == Set(v3).union([ObjectIdentifier(StoredWorklogPreference.self)]))
        #expect(v4.count == v3.count + 1)
        #expect(SchemaV4.versionIdentifier == Schema.Version(4, 0, 0))
    }

    @Test("the migration plan ends at SchemaV4 with three lightweight stages")
    func migrationPlanEndsAtSchemaV4() {
        let schemas = SessionSchemaMigrationPlan.schemas
        #expect(schemas.count == 4)
        #expect(schemas.last?.versionIdentifier == SchemaV4.versionIdentifier)
        #expect(SessionSchemaMigrationPlan.stages.count == 3)
    }

    @Test("a default StoredWorklogPreference counts overtime as focus, on its own fixed id")
    func defaultPreference() {
        let preference = StoredWorklogPreference()
        #expect(preference.id == WorklogStoreIdentifiers.worklogPreference)
        #expect(preference.id == UUID(uuidString: "00000000-0000-0000-0000-000000000004")!)
        #expect(preference.overtimeCountsAsFocus == true)

        let others: [UUID] = [
            SessionStoreIdentifiers.liveSnapshot,
            SettingsStoreIdentifiers.settings,
            SessionEnrichmentStoreIdentifiers.notificationSoundPreference,
        ]
        for other in others {
            #expect(WorklogStoreIdentifiers.worklogPreference != other)
        }
    }

    @Test("a StoredWorklogPreference survives closing and reopening an on-disk SchemaV4 store")
    func preferencePersistsAcrossReopen() throws {
        let url = temporaryStoreURL()
        defer { try? FileManager.default.removeItem(at: url) }

        do {
            let container = try makeContainer(at: url, schema: SchemaV4.self)
            let context = ModelContext(container)
            context.insert(StoredWorklogPreference(overtimeCountsAsFocus: false))
            try context.save()
        }

        let reopened = try makeContainer(at: url, schema: SchemaV4.self)
        let rows = try ModelContext(reopened).fetch(FetchDescriptor<StoredWorklogPreference>())
        #expect(rows.count == 1)
        #expect(rows.first?.id == WorklogStoreIdentifiers.worklogPreference)
        #expect(rows.first?.overtimeCountsAsFocus == false)
    }
}
