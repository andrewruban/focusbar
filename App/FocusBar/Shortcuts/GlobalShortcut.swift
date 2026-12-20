import Foundation

/// FocusBar's two global shortcuts (global-hotkeys spec AC-06). Fixed in v1 — there is no remap UI
/// (spec §3) — so the combinations are constants here rather than a stored preference.
///
/// Each shortcut is a **virtual key code**, not a character. A key code names a physical key
/// position, so switching input source — to AZERTY, Dvorak or a layout with no Latin letters —
/// never changes which key acts (AC-15). What the key is *called* in the settings window and the
/// popover is a separate question answered by `KeyLabelProviding`.
enum GlobalShortcut: CaseIterable, Hashable, Sendable {
    case startPause
    case finish

    /// The modifier keys both shortcuts use. Control-Option-Command was chosen from the spec's
    /// competitive scan: Control-Option and Option-Command are crowded by window managers,
    /// launchers and macOS itself (spec §1).
    struct Modifiers: OptionSet, Hashable, Sendable {
        let rawValue: Int
        static let control = Modifiers(rawValue: 1 << 0)
        static let option = Modifiers(rawValue: 1 << 1)
        static let command = Modifiers(rawValue: 1 << 2)
    }

    /// The key's position on a US (ANSI) keyboard — `kVK_ANSI_P` and `kVK_ANSI_F` in the system's
    /// key-code table. Spelled as literals so this type needs no system framework; the registrar
    /// adapter is the only place that talks to the system.
    var keyCode: UInt32 {
        switch self {
        case .startPause: return 0x23
        case .finish: return 0x03
        }
    }

    var modifiers: Modifiers { [.control, .option, .command] }

    /// The letter on that key on a US keyboard — the label used when the Engineer has no Latin
    /// layout (AC-15), and the one the spec and user guide name.
    var usLetter: String {
        switch self {
        case .startPause: return "P"
        case .finish: return "F"
        }
    }
}
