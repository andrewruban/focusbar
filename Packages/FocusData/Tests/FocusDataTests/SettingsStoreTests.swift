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

    @Test("the second write over an existing row replaces EVERY field, not only focusSeconds (review round 4, F5)")
    func secondWriteOverwritesEveryField() async throws {
        // The prior test above only ever checked `focusDuration` after the second (update) write —
        // mutation-verified that hardcoding any of the other five fields on the update-over-an-
        // existing-row branch (`SettingsStore.saveSettings`'s upsert) left the whole gate green.
        // Every second-and-later save in the product's life goes down this branch, so this checks
        // the full round-trip explicitly.
        let container = try makeTestStoreContainer()
        let store = SettingsStore(container: container)
        try await store.saveSettings(AppSettings(
            focusDuration: .seconds(3000), shortBreakDuration: .seconds(600),
            longBreakDuration: .seconds(1800), focusesBeforeLongBreak: 3,
            overtimeEnabled: true, autoStartEnabled: false
        ))
        let second = AppSettings(
            focusDuration: .seconds(1500), shortBreakDuration: .seconds(300),
            longBreakDuration: .seconds(900), focusesBeforeLongBreak: 4,
            overtimeEnabled: false, autoStartEnabled: true
        )
        try await store.saveSettings(second)

        #expect(try await store.loadSettings() == second, "every field of the second write must fully replace the first — not just focusDuration")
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

    @Test("a stored duration past the crash-safety overflow ceiling never traps — it surfaces as non-positive instead (review round 7, R7-13)")
    func overflowingStoredFieldNeverTraps() async throws {
        let container = try makeTestStoreContainer()
        let context = ModelContext(container)
        // `Duration.seconds(_:)` traps on a value whose Int64-seconds conversion overflows —
        // the exact branch F11/F22 exist to guard, previously covered only on the NaN half.
        context.insert(makeStoredSettings(shortBreakSeconds: SettingsStore.maxFiniteSeconds * 10))
        try context.save()

        let store = SettingsStore(container: container)
        let loaded = try #require(try await store.loadSettings())
        #expect(loaded.shortBreakDuration <= .zero)
    }

    @Test("a stored duration one second below the overflow ceiling is still accepted (review round 7, R7-13; renamed round 8, R8-9 — the ceiling itself is strictly excluded, see the sibling test below)")
    func justBelowTheOverflowCeilingIsStillAccepted() async throws {
        let container = try makeTestStoreContainer()
        let context = ModelContext(container)
        context.insert(makeStoredSettings(shortBreakSeconds: SettingsStore.maxFiniteSeconds - 1))
        try context.save()

        let store = SettingsStore(container: container)
        let loaded = try #require(try await store.loadSettings())
        #expect(loaded.shortBreakDuration == .seconds(SettingsStore.maxFiniteSeconds - 1))
    }

    @Test("a stored duration exactly AT the overflow ceiling is rejected, not accepted — safeDuration's guard is a strict less-than (review round 8, R8-9)")
    func exactlyAtTheOverflowCeilingIsRejected() async throws {
        // The prior test's name claimed this case ("exactly at the ceiling") was still accepted,
        // but `safeDuration`'s own guard is `abs(seconds) < maxFiniteSeconds` — strict, so equality
        // is excluded. That prior test in fact stored `maxFiniteSeconds - 1`, one below the
        // boundary it named; this test covers the boundary itself.
        let container = try makeTestStoreContainer()
        let context = ModelContext(container)
        context.insert(makeStoredSettings(shortBreakSeconds: SettingsStore.maxFiniteSeconds))
        try context.save()

        let store = SettingsStore(container: container)
        let loaded = try #require(try await store.loadSettings())
        #expect(
            loaded.shortBreakDuration <= .zero,
            "a value exactly at the ceiling must be treated the same as one past it — sanitized to .zero, not latched"
        )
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
