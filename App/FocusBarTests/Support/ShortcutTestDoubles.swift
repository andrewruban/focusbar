import Foundation
@testable import FocusBar

/// A `GlobalShortcutRegistering` that grants every claim unless `outcomes` says otherwise, records
/// what it holds, and delivers key events only for held shortcuts — as the system service does.
@MainActor
final class RecordingShortcutRegistrar: GlobalShortcutRegistering {
    var onEvent: ((ShortcutKeyEvent) -> Void)?
    /// The availability a claim of each shortcut returns; absent means `.available`.
    var outcomes: [GlobalShortcut: ShortcutAvailability] = [:]
    private(set) var held: Set<GlobalShortcut> = []
    private(set) var claimCount = 0

    func claim(_ shortcut: GlobalShortcut) -> ShortcutAvailability {
        claimCount += 1
        let outcome = outcomes[shortcut] ?? .available
        if outcome == .available { held.insert(shortcut) } else { held.remove(shortcut) }
        return outcome
    }

    func release(_ shortcut: GlobalShortcut) { held.remove(shortcut) }

    /// Delivers `event` as the service would: dropped unless its shortcut is held.
    func emit(_ event: ShortcutKeyEvent) {
        guard held.contains(event.shortcut) else { return }
        onEvent?(event)
    }
}

/// A `KeyLabelProviding` with a fixed layout: `characters` maps a key code to what it types.
@MainActor
final class FixedKeyLabelProvider: KeyLabelProviding {
    var characters: [UInt32: String]
    var onChange: (() -> Void)?

    init(characters: [UInt32: String] = [0x23: "p", 0x03: "f"]) { self.characters = characters }

    func character(forKeyCode keyCode: UInt32) -> String? { characters[keyCode] }

    /// Simulates an input-source switch.
    func change(to characters: [UInt32: String]) {
        self.characters = characters
        onChange?()
    }
}
