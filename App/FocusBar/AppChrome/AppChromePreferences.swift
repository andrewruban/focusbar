import Foundation

/// How the menu-bar item draws the timer (app-chrome-settings spec AC-07). The raw values are what
/// the preference stores (ADR-0001), so renaming a case is a stored-data change, not a refactor.
///
/// A minutes-only format is deliberately absent (spec §8, an open question owned by Andrii R): the
/// enum is the one place a case would be added.
enum MenuBarTitleFormat: String, CaseIterable, Sendable {
    /// The state glyph and the time — what FocusBar drew before this setting existed.
    case iconAndTime
    /// The time alone: narrower, but focus, break and paused look alike (spec §1 ¶3).
    case timeOnly
    /// The state glyph alone: narrowest, but the time is hidden.
    case iconOnly

    /// Off by default means today's look for anyone who never opens the section (spec §1 ¶3).
    static let `default`: MenuBarTitleFormat = .iconAndTime
}

/// Every preference FocusBar itself defines in the preferences domain — the one list a reset clears
/// (spec AC-09; §6 "Reset completeness": 0 of them carried over). What macOS remembers for the app
/// on its own (the menu-bar item's position, a window's frame) is not here and a reset leaves it,
/// so the menu-bar item never moves (CONTEXT, "Local data").
///
/// A new FocusBar preference must be added here, or a reset leaves it behind: the keys are declared
/// only here, and every reader and writer — `UserDefaultsAppChromePreferences` and the note-prompt
/// boundary's `UserDefaults` extension — uses these constants rather than its own literal.
enum FocusBarPreferenceKeys {
    static let showsDockIcon = "app-chrome.showsDockIcon"
    static let menuBarTitleFormat = "app-chrome.menuBarTitleFormat"
    /// `NotePromptModel`'s upgrade boundary (session-flow R2-F2).
    static let notePromptBoundaryEstablished = "session-flow.notePromptBoundaryEstablished"
    static let notePromptBoundarySessionID = "session-flow.notePromptBoundarySessionID"
    /// The global shortcuts switch (global-hotkeys ADR-0005). Absent means on.
    static let globalShortcutsEnabled = "global-hotkeys.enabled"

    static let all: [String] = [
        showsDockIcon, menuBarTitleFormat, notePromptBoundaryEstablished, notePromptBoundarySessionID,
        globalShortcutsEnabled,
    ]
}

/// The Dock and menu-bar format choices (ADR-0001). Kept in the preferences domain, not the store,
/// because `AppDelegate.main()` must know the presentation before the run loop and before the store
/// opens — and in a launch where the store never opens at all (spec AC-06b, AC-14).
///
/// These writes do not go through `SessionPersistenceCoordinator`: they are not store writes, and
/// the preferences domain reports no write failure for the coordinator to count (ADR-0001,
/// Negative).
protocol AppChromePreferenceStoring: AnyObject {
    var showsDockIcon: Bool { get set }
    var menuBarTitleFormat: MenuBarTitleFormat { get set }
    /// The global shortcuts switch (global-hotkeys ADR-0005) — here rather than in the store for
    /// the same reasons as the two above: it is read at launch whether or not the store opens, so a
    /// launch with an unreachable history neither blocks nor loses it (spec AC-12).
    var globalShortcutsEnabled: Bool { get set }
    /// Removes every key in `FocusBarPreferenceKeys.all` — the reset's preferences step
    /// (ADR-0003). Afterwards every reader sees its first-launch default.
    func clearFocusBarPreferences()
}

/// The production adapter over a `UserDefaults` — `.standard` in the app, a throwaway suite in tests.
final class UserDefaultsAppChromePreferences: AppChromePreferenceStoring {
    private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    /// Absent reads as `false`: no Dock icon, today's behaviour.
    var showsDockIcon: Bool {
        get { defaults.bool(forKey: FocusBarPreferenceKeys.showsDockIcon) }
        set { defaults.set(newValue, forKey: FocusBarPreferenceKeys.showsDockIcon) }
    }

    /// Absent, or a value this build does not know — written by a later version, or damaged —
    /// reads as the default rather than failing: the format is cosmetic and the menu bar must draw.
    var menuBarTitleFormat: MenuBarTitleFormat {
        get {
            defaults.string(forKey: FocusBarPreferenceKeys.menuBarTitleFormat)
                .flatMap(MenuBarTitleFormat.init(rawValue:)) ?? .default
        }
        set { defaults.set(newValue.rawValue, forKey: FocusBarPreferenceKeys.menuBarTitleFormat) }
    }

    /// Absent reads as `true`: the shortcuts are on by default (spec AC-06), including straight
    /// after a reset removed the key (AC-11).
    var globalShortcutsEnabled: Bool {
        get { defaults.object(forKey: FocusBarPreferenceKeys.globalShortcutsEnabled) as? Bool ?? true }
        set { defaults.set(newValue, forKey: FocusBarPreferenceKeys.globalShortcutsEnabled) }
    }

    func clearFocusBarPreferences() {
        for key in FocusBarPreferenceKeys.all {
            defaults.removeObject(forKey: key)
        }
    }
}
