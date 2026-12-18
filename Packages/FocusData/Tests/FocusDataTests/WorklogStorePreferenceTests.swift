import Foundation
import Testing
import SwiftData
@testable import FocusData

/// T3 (AC-14, AC-16): the overtime-counts-as-focus preference on `WorklogStore`, against real
/// containers. The round-trip across a reopen is the on-disk case; the rest use in-memory ones.
@Suite("WorklogStore preference")
struct WorklogStorePreferenceTests {

    @Test("a store with no preference row reads as true (AC-14)")
    func missingRowReadsTrue() async throws {
        let store = WorklogStore(container: try makeTestStoreContainer())
        #expect(try await store.loadOvertimeCountsAsFocus() == true)
    }

    @Test("a saved false loads as false, and a later true loads as true")
    func saveThenLoad() async throws {
        let store = WorklogStore(container: try makeTestStoreContainer())
        try await store.saveOvertimeCountsAsFocus(false)
        #expect(try await store.loadOvertimeCountsAsFocus() == false)
        try await store.saveOvertimeCountsAsFocus(true)
        #expect(try await store.loadOvertimeCountsAsFocus() == true)
    }

    @Test("a saved false survives dropping the container and reopening the same on-disk store (AC-16)")
    func survivesReopen() async throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("focusbar-worklog-pref-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("store.sqlite")

        do {
            let store = WorklogStore(container: try makeStoreContainer(at: url))
            try await store.saveOvertimeCountsAsFocus(false)
        }

        let reopened = WorklogStore(container: try makeStoreContainer(at: url))
        #expect(try await reopened.loadOvertimeCountsAsFocus() == false)
    }

    @Test("ten alternating saves leave exactly one row, on the fixed identifier")
    func upsertKeepsOneRow() async throws {
        let container = try makeTestStoreContainer()
        let store = WorklogStore(container: container)
        for i in 0..<10 { try await store.saveOvertimeCountsAsFocus(i % 2 == 0) }

        let rows = try ModelContext(container).fetch(FetchDescriptor<StoredWorklogPreference>())
        #expect(rows.count == 1)
        #expect(rows.first?.id == WorklogStoreIdentifiers.worklogPreference)
        #expect(rows.first?.overtimeCountsAsFocus == false, "the tenth save (i == 9) wrote false")
    }

    @Test("saving the preference changes no session, note, settings or sound-preference row")
    func saveTouchesNothingElse() async throws {
        let container = try makeTestStoreContainer()
        let session = makeStoredFocusSession(title: "untouched", completedAt: Date(timeIntervalSince1970: 1_700_000_000))
        let setup = ModelContext(container)
        setup.insert(session)
        setup.insert(StoredSessionNote(id: session.id, noteText: "kept"))
        setup.insert(makeStoredSettings())
        setup.insert(StoredNotificationSoundPreference(soundMuted: true))
        try setup.save()

        try await WorklogStore(container: container).saveOvertimeCountsAsFocus(false)

        let context = ModelContext(container)
        let sessions = try context.fetch(FetchDescriptor<StoredFocusSession>())
        #expect(sessions.count == 1)
        #expect(sessions.first?.title == "untouched")
        #expect(sessions.first?.actualSeconds == 1500)
        let notes = try context.fetch(FetchDescriptor<StoredSessionNote>())
        #expect(notes.count == 1)
        #expect(notes.first?.noteText == "kept")
        let settings = try context.fetch(FetchDescriptor<StoredSettings>())
        #expect(settings.count == 1)
        #expect(settings.first?.focusSeconds == 3000)
        let sound = try context.fetch(FetchDescriptor<StoredNotificationSoundPreference>())
        #expect(sound.count == 1)
        #expect(sound.first?.soundMuted == true)
    }
}
