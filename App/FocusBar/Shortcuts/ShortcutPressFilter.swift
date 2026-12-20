import Foundation

/// One press of a global shortcut: its key going down after it was last up, and when that happened.
/// The time is the key-down's, not the moment FocusBar handles the press — finish's two-second
/// window is measured between the Engineer's presses (spec AC-05, ADR-0004), however long a press
/// waits in the queue.
struct ShortcutPress: Equatable, Sendable {
    let shortcut: GlobalShortcut
    let at: ContinuousClock.Instant
}

/// Turns the raw key-down / key-up events the registrar forwards into presses (SAD §8, "What counts
/// as a press").
///
/// A key-down while that shortcut is already down is a repeat and is dropped: holding a combination
/// acts once and shows nothing more (AC-05). Whether the system's hot-key service sends repeats at
/// all is not something the app relies on — the rule holds either way. The rule lives here, in a
/// value type the suite tests, rather than in the system adapter, which only the running app
/// exercises (ADR-0001).
///
/// A new press is the letter key going down again; the modifiers do not have to be released in
/// between, because the service reports a key-up when the letter is released.
struct ShortcutPressFilter {
    private var held: Set<GlobalShortcut> = []

    /// The press this key-down makes, or `nil` for a repeat.
    mutating func keyDown(_ shortcut: GlobalShortcut, at time: ContinuousClock.Instant) -> ShortcutPress? {
        guard held.insert(shortcut).inserted else { return nil }
        return ShortcutPress(shortcut: shortcut, at: time)
    }

    mutating func keyUp(_ shortcut: GlobalShortcut) {
        held.remove(shortcut)
    }

    /// Forgets every held key. Called when the combinations are released (switch off, quit): a
    /// key-up that arrives after the release would never be delivered, and a stale "held" entry
    /// would swallow the first press after the combinations are taken again.
    mutating func releaseAll() {
        held.removeAll()
    }
}
