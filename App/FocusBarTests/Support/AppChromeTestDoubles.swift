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
    var showsDockIcon = false { didSet { record(FocusBarPreferenceKeys.showsDockIcon) } }
    var menuBarTitleFormat: MenuBarTitleFormat = .default { didSet { record(FocusBarPreferenceKeys.menuBarTitleFormat) } }
    var globalShortcutsEnabled = true { didSet { record(FocusBarPreferenceKeys.globalShortcutsEnabled) } }
    var welcomeFinished = false { didSet { record(FocusBarPreferenceKeys.welcomeFinished) } }
    private(set) var clearCalls = 0
    /// Every key written, in order — first-run-onboarding's "0 writes of an unchanged choice"
    /// (spec §6) counts these. A clear empties the presence set but not this log.
    private(set) var writes: [String] = []
    /// The keys present, as `UserDefaults` would hold them: written and not since cleared.
    private var present: Set<String> = []

    var holdsAnyEngineerPreference: Bool {
        !present.isDisjoint(with: FocusBarPreferenceKeys.engineerPreferenceKeys)
    }

    func clearFocusBarPreferences() {
        clearCalls += 1
        showsDockIcon = false
        menuBarTitleFormat = .default
        globalShortcutsEnabled = true
        welcomeFinished = false
        present = []
    }

    private func record(_ key: String) {
        writes.append(key)
        present.insert(key)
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
