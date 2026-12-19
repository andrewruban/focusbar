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
