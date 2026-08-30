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

    /// Selects one of `AppSettings`' three duration columns, so the overflow/NaN-ceiling tests
    /// below can be parameterized over all three instead of exercising only one (review round 14,
    /// R14-6, test-adequacy): every test in this group previously drove `shortBreakSeconds` alone
    /// — `loadSettings()` applies `safeDuration` identically to all three columns, but nothing
    /// PROVED that; removing the overflow guard from `focusSeconds`'/`longBreakSeconds`'
    /// initializers (keeping only the NaN-finiteness half) left `SettingsStoreTests` AND the app
    /// bundle green, and `Duration.seconds(1e300)` is a genuine hard trap
    /// (`Fatal error: Double value cannot be converted to _Int128`), not merely a wrong value — a
    /// corrupted/legacy/hand-edited row with an out-of-range `focusSeconds` or `longBreakSeconds`
    /// would crash the app at launch with the gate green.
    enum DurationColumn: CaseIterable {
        case focus, shortBreak, longBreak

        func makeRow(_ seconds: Double) -> StoredSettings {
            switch self {
            case .focus: return makeStoredSettings(focusSeconds: seconds)
            case .shortBreak: return makeStoredSettings(shortBreakSeconds: seconds)
            case .longBreak: return makeStoredSettings(longBreakSeconds: seconds)
            }
        }

        func duration(of settings: AppSettings) -> Duration {
            switch self {
            case .focus: return settings.focusDuration
            case .shortBreak: return settings.shortBreakDuration
            case .longBreak: return settings.longBreakDuration
            }
        }
    }

    @Test(
        "a stored duration past the crash-safety overflow ceiling never traps, on ANY of the three duration columns — it surfaces as non-positive instead (review round 7, R7-13; parameterized round 14, R14-6)",
        arguments: DurationColumn.allCases
    )
    func overflowingStoredFieldNeverTraps(_ column: DurationColumn) async throws {
        let container = try makeTestStoreContainer()
        let context = ModelContext(container)
        // `Duration.seconds(_:)` traps on a value whose Int64-seconds conversion overflows —
        // the exact branch F11/F22 exist to guard, previously covered only on the NaN half.
        context.insert(column.makeRow(SettingsStore.maxFiniteSeconds * 10))
        try context.save()

        let store = SettingsStore(container: container)
        let loaded = try #require(try await store.loadSettings())
        #expect(column.duration(of: loaded) <= .zero)
    }

    @Test(
        "a stored duration one second below the overflow ceiling is still accepted, on ANY of the three duration columns (review round 7, R7-13; renamed round 8, R8-9 — the ceiling itself is strictly excluded, see the sibling test below; parameterized round 14, R14-6)",
        arguments: DurationColumn.allCases
    )
    func justBelowTheOverflowCeilingIsStillAccepted(_ column: DurationColumn) async throws {
        let container = try makeTestStoreContainer()
        let context = ModelContext(container)
        context.insert(column.makeRow(SettingsStore.maxFiniteSeconds - 1))
        try context.save()

        let store = SettingsStore(container: container)
        let loaded = try #require(try await store.loadSettings())
        #expect(column.duration(of: loaded) == .seconds(SettingsStore.maxFiniteSeconds - 1))
    }

    @Test(
        "a stored duration exactly AT the overflow ceiling is rejected, not accepted, on ANY of the three duration columns — safeDuration's guard is a strict less-than (review round 8, R8-9; parameterized round 14, R14-6)",
        arguments: DurationColumn.allCases
    )
    func exactlyAtTheOverflowCeilingIsRejected(_ column: DurationColumn) async throws {
        // The prior test's name claimed this case ("exactly at the ceiling") was still accepted,
        // but `safeDuration`'s own guard is `abs(seconds) < maxFiniteSeconds` — strict, so equality
        // is excluded. That prior test in fact stored `maxFiniteSeconds - 1`, one below the
        // boundary it named; this test covers the boundary itself.
        let container = try makeTestStoreContainer()
        let context = ModelContext(container)
        context.insert(column.makeRow(SettingsStore.maxFiniteSeconds))
        try context.save()

        let store = SettingsStore(container: container)
        let loaded = try #require(try await store.loadSettings())
        #expect(
            column.duration(of: loaded) <= .zero,
            "a value exactly at the ceiling must be treated the same as one past it — sanitized to .zero, not latched"
        )
    }

    @Test("a non-finite stored duration never traps, on ANY of the three duration columns — it surfaces as non-positive instead (parameterized round 14, R14-6)", arguments: DurationColumn.allCases)
    func nonFiniteFieldNeverTraps(_ column: DurationColumn) async throws {
        let container = try makeTestStoreContainer()
        let context = ModelContext(container)
        context.insert(column.makeRow(.nan))
        try context.save()

        let store = SettingsStore(container: container)
        let loaded = try #require(try await store.loadSettings())
        #expect(column.duration(of: loaded) <= .zero)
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
