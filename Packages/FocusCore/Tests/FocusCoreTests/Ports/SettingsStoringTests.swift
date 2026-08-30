import Testing
@testable import FocusCore

/// Compile-time contract test (T2): a minimal in-memory conformance proves the protocol's shape
/// is usable end to end with only FocusCore domain types — no SwiftData, no AppKit in the
/// signature.
@Suite("SettingsStoring port")
struct SettingsStoringTests {

    actor InMemorySettingsStoring: SettingsStoring {
        private var stored: AppSettings?

        func loadSettings() throws -> AppSettings? { stored }
        func saveSettings(_ settings: AppSettings) throws { stored = settings }
    }

    private func makeAppSettings(
        focusDuration: Duration = .seconds(1500),
        shortBreakDuration: Duration = .seconds(300),
        longBreakDuration: Duration = .seconds(900),
        focusesBeforeLongBreak: Int = 4,
        overtimeEnabled: Bool = true,
        autoStartEnabled: Bool = false
    ) -> AppSettings {
        AppSettings(
            focusDuration: focusDuration,
            shortBreakDuration: shortBreakDuration,
            longBreakDuration: longBreakDuration,
            focusesBeforeLongBreak: focusesBeforeLongBreak,
            overtimeEnabled: overtimeEnabled,
            autoStartEnabled: autoStartEnabled
        )
    }

    @Test("no row present returns nil")
    func loadWithNoStoredRowReturnsNil() async throws {
        let store = InMemorySettingsStoring()
        #expect(try await store.loadSettings() == nil)
    }

    @Test("a conforming store round-trips a rhythm exactly")
    func settingsRoundTrip() async throws {
        let store = InMemorySettingsStoring()
        let settings = makeAppSettings()
        try await store.saveSettings(settings)
        #expect(try await store.loadSettings() == settings)
    }
}
