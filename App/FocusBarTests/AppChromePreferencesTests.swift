import Testing
import Foundation
@testable import FocusBar

/// app-chrome-settings T3 — the two presentation preferences in the preferences domain (ADR-0001)
/// and the one list of FocusBar-defined preference keys a reset clears (spec AC-09, §6 "Reset
/// completeness"). Every test runs against its own throwaway suite, never `UserDefaults.standard`.
@Suite struct AppChromePreferencesTests {

    /// A fresh, empty suite and its name, removed when the test ends.
    static func throwawaySuite() -> (UserDefaults, String) {
        let name = "focusbar-tests.app-chrome.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return (defaults, name)
    }

    @Test("defaults: no Dock icon, icon and time")
    func defaults() {
        let (suite, name) = Self.throwawaySuite()
        defer { suite.removePersistentDomain(forName: name) }
        let prefs = UserDefaultsAppChromePreferences(defaults: suite)

        #expect(prefs.showsDockIcon == false)
        #expect(prefs.menuBarTitleFormat == .iconAndTime)
    }

    @Test("both values round-trip, and a second adapter over the same suite reads them (AC-05, AC-07)")
    func roundTrip() {
        let (suite, name) = Self.throwawaySuite()
        defer { suite.removePersistentDomain(forName: name) }
        let prefs = UserDefaultsAppChromePreferences(defaults: suite)

        for format in MenuBarTitleFormat.allCases {
            prefs.menuBarTitleFormat = format
            #expect(UserDefaultsAppChromePreferences(defaults: suite).menuBarTitleFormat == format)
        }
        prefs.showsDockIcon = true
        #expect(UserDefaultsAppChromePreferences(defaults: suite).showsDockIcon == true)
        prefs.showsDockIcon = false
        #expect(UserDefaultsAppChromePreferences(defaults: suite).showsDockIcon == false)
    }

    @Test("a stored format FocusBar does not know reads as the default")
    func unknownFormatReadsAsDefault() {
        let (suite, name) = Self.throwawaySuite()
        defer { suite.removePersistentDomain(forName: name) }
        suite.set("minutesOnly", forKey: FocusBarPreferenceKeys.menuBarTitleFormat)
        #expect(UserDefaultsAppChromePreferences(defaults: suite).menuBarTitleFormat == .iconAndTime)
        suite.set(42, forKey: FocusBarPreferenceKeys.menuBarTitleFormat)
        #expect(UserDefaultsAppChromePreferences(defaults: suite).menuBarTitleFormat == .iconAndTime)
    }

    @Test("clearing removes the four FocusBar-defined keys and nothing else in the suite (AC-09)")
    func clearRemovesExactlyTheListedKeys() {
        let (suite, name) = Self.throwawaySuite()
        defer { suite.removePersistentDomain(forName: name) }
        let prefs = UserDefaultsAppChromePreferences(defaults: suite)
        prefs.showsDockIcon = true
        prefs.menuBarTitleFormat = .iconOnly
        prefs.globalShortcutsEnabled = false
        prefs.welcomeFinished = true
        suite.notePromptBoundaryEstablished = true
        suite.notePromptBoundarySessionID = UUID()
        // Stands for what macOS remembers for the app on its own (a window frame, the menu-bar
        // item's position): not FocusBar's, so a reset leaves it (CONTEXT, "Local data").
        suite.set("{{0, 0}, {480, 320}}", forKey: "NSWindow Frame FocusBarSettings")

        #expect(Set(FocusBarPreferenceKeys.all).count == 6)
        for key in FocusBarPreferenceKeys.all {
            #expect(suite.object(forKey: key) != nil, "precondition: \(key) was written")
        }

        prefs.clearFocusBarPreferences()

        for key in FocusBarPreferenceKeys.all {
            #expect(suite.object(forKey: key) == nil, "\(key) survived the clear")
        }
        #expect(suite.string(forKey: "NSWindow Frame FocusBarSettings") != nil)
        #expect(prefs.showsDockIcon == false && prefs.menuBarTitleFormat == .iconAndTime)
        #expect(prefs.globalShortcutsEnabled == true, "absent reads as on")
        #expect(suite.notePromptBoundaryEstablished == false && suite.notePromptBoundarySessionID == nil)
    }

    @Test("the note-prompt boundary is stored under the keys the list names")
    func notePromptKeysAreListed() {
        let (suite, name) = Self.throwawaySuite()
        defer { suite.removePersistentDomain(forName: name) }
        let id = UUID()
        suite.notePromptBoundaryEstablished = true
        suite.notePromptBoundarySessionID = id
        #expect(suite.bool(forKey: FocusBarPreferenceKeys.notePromptBoundaryEstablished))
        #expect(suite.string(forKey: FocusBarPreferenceKeys.notePromptBoundarySessionID) == id.uuidString)
    }
}
