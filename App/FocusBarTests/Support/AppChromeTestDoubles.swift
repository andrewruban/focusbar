import Foundation
@testable import FocusBar

// Test support for app-chrome-settings: a presentation double and throwaway preferences, so no test
// switches the test host's Dock presentation or writes the developer's real FocusBar preferences.

/// A `PresentationApplying` that records every presentation it is asked to apply, in order.
@MainActor
final class RecordingPresentation: PresentationApplying {
    private(set) var applied: [AppPresentation] = []
    func apply(_ presentation: AppPresentation) { applied.append(presentation) }
}

/// `UserDefaultsAppChromePreferences` over a fresh, empty suite. Call `discard()` when done (a
/// `defer` in the test) to remove the suite's file.
final class ThrowawayAppChromePreferences {
    let suiteName = "focusbar-tests.app-chrome.\(UUID().uuidString)"
    let defaults: UserDefaults
    let preferences: UserDefaultsAppChromePreferences

    init() {
        defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        preferences = UserDefaultsAppChromePreferences(defaults: defaults)
    }

    func discard() { defaults.removePersistentDomain(forName: suiteName) }
}

/// Preferences that live only in memory — for a composition test that wires the App section but
/// never reads its preferences back, so it leaves no preferences domain behind.
final class InMemoryAppChromePreferences: AppChromePreferenceStoring {
    var showsDockIcon = false
    var menuBarTitleFormat: MenuBarTitleFormat = .default
    var globalShortcutsEnabled = true
    private(set) var clearCalls = 0

    func clearFocusBarPreferences() {
        clearCalls += 1
        showsDockIcon = false
        menuBarTitleFormat = .default
        globalShortcutsEnabled = true
    }
}

extension AppComposition.AppChromeDependencies {
    /// Doubles for all three: no test registers the host as a login item, switches its Dock
    /// presentation or writes the developer's FocusBar preferences.
    @MainActor
    static func forTesting(
        preferences: any AppChromePreferenceStoring = InMemoryAppChromePreferences(),
        loginItem: any LoginItemControlling = FakeLoginItem(),
        presentation: any PresentationApplying = RecordingPresentation()
    ) -> Self {
        Self(preferences: preferences, loginItem: loginItem, presentation: presentation)
    }
}
