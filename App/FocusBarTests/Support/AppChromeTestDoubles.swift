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
