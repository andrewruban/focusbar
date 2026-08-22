import Testing
import SwiftData
import FocusCore
@testable import FocusData

/// T3: SettingsStore, the SwiftData implementation of SettingsStoring.
@Suite("SettingsStore")
struct SettingsStoreTests {

    @Test("no row present returns nil — the fresh-install case")
    func loadWithNoRowReturnsNil() async throws {
        let store = SettingsStore(container: try makeTestStoreContainer())
        #expect(try await store.loadSettings() == nil)
    }

    @Test("a valid row round-trips exactly")
    func validRowRoundTrips() async throws {
        let container = try makeTestStoreContainer()
        let store = SettingsStore(container: container)
        let settings = AppSettings(
            focusDuration: .seconds(3000),
            shortBreakDuration: .seconds(600),
            longBreakDuration: .seconds(1800),
            focusesBeforeLongBreak: 3,
            overtimeEnabled: true,
            autoStartEnabled: false
        )
        try await store.saveSettings(settings)
        #expect(try await store.loadSettings() == settings)
    }

    @Test("writing twice never creates a second row")
    func writingTwiceUpsertsOntoOneRow() async throws {
        let container = try makeTestStoreContainer()
        let store = SettingsStore(container: container)
        try await store.saveSettings(AppSettings(
            focusDuration: .seconds(3000), shortBreakDuration: .seconds(600),
            longBreakDuration: .seconds(1800), focusesBeforeLongBreak: 3,
            overtimeEnabled: true, autoStartEnabled: false
        ))
        try await store.saveSettings(AppSettings(
            focusDuration: .seconds(1500), shortBreakDuration: .seconds(300),
            longBreakDuration: .seconds(900), focusesBeforeLongBreak: 4,
            overtimeEnabled: false, autoStartEnabled: true
        ))
        let context = ModelContext(container)
        let rows = try context.fetch(FetchDescriptor<StoredSettings>())
        #expect(rows.count == 1)
        #expect(try await store.loadSettings()?.focusDuration == .seconds(1500))
    }

    @Test("a corrupted focusSeconds field surfaces distinctly — the other three numbers stay intact (AC-04b)")
    func corruptedFieldSurfacesDistinctly() async throws {
        let container = try makeTestStoreContainer()
        let context = ModelContext(container)
        context.insert(makeCorruptStoredSettings(focusSeconds: -1))
        try context.save()

        let store = SettingsStore(container: container)
        let loaded = try #require(try await store.loadSettings())
        #expect(loaded.focusDuration <= .zero) // the corrupted field, still distinguishable
        #expect(loaded.shortBreakDuration == .seconds(600)) // untouched, still valid
        #expect(loaded.longBreakDuration == .seconds(1800)) // untouched, still valid
        #expect(loaded.focusesBeforeLongBreak == 3) // untouched, still valid
    }

    @Test("a non-finite stored duration never traps — it surfaces as non-positive instead")
    func nonFiniteFieldNeverTraps() async throws {
        let container = try makeTestStoreContainer()
        let context = ModelContext(container)
        context.insert(makeStoredSettings(shortBreakSeconds: .nan))
        try context.save()

        let store = SettingsStore(container: container)
        let loaded = try #require(try await store.loadSettings())
        #expect(loaded.shortBreakDuration <= .zero)
    }

    @Test("a sub-1 focusesBeforeLongBreak surfaces distinctly, independent of the duration fields (AC-04b)")
    func corruptedThresholdSurfacesDistinctly() async throws {
        let container = try makeTestStoreContainer()
        let context = ModelContext(container)
        context.insert(makeStoredSettings(focusesBeforeLongBreak: 0))
        try context.save()

        let store = SettingsStore(container: container)
        let loaded = try #require(try await store.loadSettings())
        #expect(loaded.focusesBeforeLongBreak == 0) // still surfaced, unvalidated by this layer
        #expect(loaded.focusDuration == .seconds(3000)) // untouched, still valid
    }
}
