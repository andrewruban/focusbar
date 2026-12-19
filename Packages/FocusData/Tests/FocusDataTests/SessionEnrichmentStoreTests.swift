import Foundation
import Testing
import SwiftData
@testable import FocusData

/// T2: SessionEnrichmentStore, the SwiftData implementation of SessionEnrichmentStoring.
@Suite("SessionEnrichmentStore")
struct SessionEnrichmentStoreTests {

    // MARK: attachNote / noteResolutionStatus

    @Test("no row present means not yet resolved")
    func noRowMeansUnresolved() async throws {
        let store = SessionEnrichmentStore(container: try makeTestStoreContainer())
        #expect(try await store.noteResolutionStatus(for: UUID()) == false)
    }

    @Test("attaching a note text marks the session resolved and the ACTUAL TEXT round-trips onto the stored row")
    func attachNoteResolvesAndRoundTrips() async throws {
        let container = try makeTestStoreContainer()
        let store = SessionEnrichmentStore(container: container)
        let id = UUID()
        try await store.attachNote("shipped the thing", to: id)
        #expect(try await store.noteResolutionStatus(for: id) == true)

        // review F12d: `noteResolutionStatus` alone is also satisfied by a nil (skip) note — it
        // proves resolution, not that the TEXT itself round-tripped. Read the row back directly, the
        // same way `saveSoundMutedRoundTripsOnOneRow` below verifies its own round-trip.
        let context = ModelContext(container)
        let rows = try context.fetch(FetchDescriptor<StoredSessionNote>(predicate: #Predicate { $0.id == id }))
        #expect(rows.first?.noteText == "shipped the thing", "the exact text attached must be what is stored, not merely SOME text")
    }

    @Test("the batched read returns exactly the asked-for sessions that have a note row, a skip included")
    func batchedResolutionMatchesTheSingleRead() async throws {
        let store = SessionEnrichmentStore(container: try makeTestStoreContainer())
        let noted = UUID(), skipped = UUID(), open = UUID(), notAsked = UUID()
        try await store.attachNote("done", to: noted)
        try await store.attachNote(nil as String?, to: skipped)
        try await store.attachNote("not in the question", to: notAsked)

        let resolved = try await store.resolvedSessionIDs(among: [noted, skipped, open])

        #expect(resolved == [noted, skipped])
        #expect(try await store.resolvedSessionIDs(among: []) == [])
    }

    @Test("attaching nil (skip) still marks the session resolved")
    func attachNilNoteStillResolves() async throws {
        let store = SessionEnrichmentStore(container: try makeTestStoreContainer())
        let id = UUID()
        try await store.attachNote(nil as String?, to: id)
        #expect(try await store.noteResolutionStatus(for: id) == true)
    }

    // MARK: recentTaskNames / recordTaskName / removeTaskName

    @Test("recentTaskNames starts empty")
    func recentTaskNamesStartsEmpty() async throws {
        let store = SessionEnrichmentStore(container: try makeTestStoreContainer())
        #expect(try await store.recentTaskNames() == [])
    }

    @Test("recordTaskName returns names most-recent-first")
    func recordTaskNameOrdersMostRecentFirst() async throws {
        let store = SessionEnrichmentStore(container: try makeTestStoreContainer())
        try await store.recordTaskName("alpha")
        try await store.recordTaskName("beta")
        try await store.recordTaskName("gamma")
        #expect(try await store.recentTaskNames() == ["gamma", "beta", "alpha"])
    }

    @Test("recording an existing name case-insensitively dedupes and bumps it to the front")
    func recordTaskNameDedupesCaseInsensitivelyAndBumps() async throws {
        let store = SessionEnrichmentStore(container: try makeTestStoreContainer())
        try await store.recordTaskName("Deep Work")
        try await store.recordTaskName("beta")
        try await store.recordTaskName("deep work")
        let names = try await store.recentTaskNames()
        #expect(names == ["deep work", "beta"])
    }

    @Test("recording a 21st distinct name evicts the least-recently-used entry")
    func recordTaskNameEvictsLRUPast20() async throws {
        let store = SessionEnrichmentStore(container: try makeTestStoreContainer())
        for i in 1...20 {
            try await store.recordTaskName("task-\(i)")
        }
        try await store.recordTaskName("task-21")
        let names = try await store.recentTaskNames()
        #expect(names.count == 20)
        #expect(!names.contains("task-1"))
        #expect(names.first == "task-21")
    }

    @Test("removeTaskName removes only the named entry, leaving the rest untouched")
    func removeTaskNameRemovesOnlyThatEntry() async throws {
        let store = SessionEnrichmentStore(container: try makeTestStoreContainer())
        try await store.recordTaskName("alpha")
        try await store.recordTaskName("beta")
        try await store.recordTaskName("gamma")
        try await store.removeTaskName("beta")
        #expect(try await store.recentTaskNames() == ["gamma", "alpha"])
    }

    @Test("removeTaskName leaves every already-recorded session's own title unchanged (AC-05, review F12b)")
    func removeTaskNameLeavesRecordedSessionTitlesUnchanged() async throws {
        let container = try makeTestStoreContainer()
        let enrichmentStore = SessionEnrichmentStore(container: container)
        let sessionStore = SessionStore(container: container)
        try await enrichmentStore.recordTaskName("beta")

        try await sessionStore.recordCompletedFocus(
            makeFocusSession(id: UUID(), title: "beta"), advancingTo: makeSnapshot()
        )
        try await enrichmentStore.removeTaskName("beta")

        let history = try await sessionStore.loadHistory()
        #expect(history.sessions.first?.title == "beta", "removing a history ENTRY must never touch an already-recorded session's own title")
    }

    // MARK: loadSoundMuted / saveSoundMuted

    @Test("loadSoundMuted defaults to false with no row present")
    func loadSoundMutedDefaultsFalse() async throws {
        let store = SessionEnrichmentStore(container: try makeTestStoreContainer())
        #expect(try await store.loadSoundMuted() == false)
    }

    @Test("saveSoundMuted round-trips and never creates a second row")
    func saveSoundMutedRoundTripsOnOneRow() async throws {
        let container = try makeTestStoreContainer()
        let store = SessionEnrichmentStore(container: container)
        try await store.saveSoundMuted(true)
        #expect(try await store.loadSoundMuted() == true)
        try await store.saveSoundMuted(false)
        #expect(try await store.loadSoundMuted() == false)

        let context = ModelContext(container)
        let rows = try context.fetch(FetchDescriptor<StoredNotificationSoundPreference>())
        #expect(rows.count == 1)
    }
}
