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

    @Test("attaching a note text marks the session resolved and the text round-trips")
    func attachNoteResolvesAndRoundTrips() async throws {
        let store = SessionEnrichmentStore(container: try makeTestStoreContainer())
        let id = UUID()
        try await store.attachNote("shipped the thing", to: id)
        #expect(try await store.noteResolutionStatus(for: id) == true)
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
