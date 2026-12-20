import Foundation

/// Whether FocusBar holds a shortcut's combination (global-hotkeys AC-07, ADR-0001). Only
/// `.available` means FocusBar receives the presses; the other two are the reasons the settings
/// window can name.
enum ShortcutAvailability: Equatable, Sendable {
    case available
    /// The system hot-key service refused the combination — another app holds it exclusively.
    case refusedBySystem
    /// An enabled macOS system shortcut (System Settings › Keyboard › Keyboard Shortcuts) uses the
    /// same combination, so FocusBar does not claim it.
    case clashesWithSystemShortcut
}

/// A raw key event for a held shortcut. What counts as a press — a key-down after a key-up — is
/// decided by `ShortcutPressFilter`, not by the registrar.
enum ShortcutKeyEvent: Equatable, Sendable {
    case down(GlobalShortcut, at: ContinuousClock.Instant)
    case up(GlobalShortcut)

    var shortcut: GlobalShortcut {
        switch self {
        case .down(let shortcut, _), .up(let shortcut): return shortcut
        }
    }
}

/// The port over the system hot-key service (global-hotkeys ADR-0001), in the feature's own terms:
/// claim or release a `GlobalShortcut`, learn its availability, receive its raw key events. The
/// adapter, `SystemHotKeyRegistrar`, does the service-specific work and nothing else; tests drive
/// `RecordingShortcutRegistrar`.
@MainActor
protocol GlobalShortcutRegistering: AnyObject {
    /// Called on the main actor for every key-down and key-up of a HELD shortcut. The service never
    /// delivers any other key, which is what AC-08's privacy promise rests on.
    var onEvent: ((ShortcutKeyEvent) -> Void)? { get set }
    /// Claims the combination. Claiming a held shortcut again is harmless and reports `.available`
    /// unless a system shortcut now clashes with it, in which case it is released.
    func claim(_ shortcut: GlobalShortcut) -> ShortcutAvailability
    /// Releases the combination so it reaches other apps. Releasing one not held is harmless.
    func release(_ shortcut: GlobalShortcut)
}
