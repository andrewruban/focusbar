import Testing
import Foundation
@testable import FocusBar

/// T6 — global-hotkeys AC-06 / AC-15: each shortcut's key is labelled by the character it types in
/// the Engineer's Latin (ASCII-capable) layout, and by its US letter when there is none.
@MainActor
@Suite("Key labels (AC-06, AC-15)")
struct KeyLabelTests {

    @Test("labels follow the provider's Latin layout, upper-cased", arguments: [
        ("p", "f", "P", "F"),        // US, British, QWERTZ, AZERTY all type P and F there
        ("l", "u", "L", "U"),        // Dvorak
    ])
    func labelsFollowTheLayout(p: String, f: String, expectedP: String, expectedF: String) {
        let provider = FixedKeyLabelProvider(characters: [0x23: p, 0x03: f])
        #expect(GlobalShortcut.startPause.keyLabel(using: provider) == expectedP)
        #expect(GlobalShortcut.finish.keyLabel(using: provider) == expectedF)
    }

    @Test("no Latin layout, or a key that types nothing printable, falls back to the US letter",
          arguments: [nil, "", " ", "\u{10}"] as [String?])
    func fallsBackToTheUSLetter(character: String?) {
        let provider = FixedKeyLabelProvider(characters: character.map { [0x23: $0] } ?? [:])
        #expect(GlobalShortcut.startPause.keyLabel(using: provider) == "P")
    }

    @Test("the combination reads Control, Option, Command, then the key")
    func combinationLabel() {
        let provider = FixedKeyLabelProvider(characters: [0x23: "l"])
        #expect(GlobalShortcut.startPause.combinationLabel(using: provider) == "⌃⌥⌘L")
        #expect(GlobalShortcut.finish.combinationLabel(using: provider) == "⌃⌥⌘F")
    }

    @Test("the system provider tells its listener when the input source changes")
    func systemProviderReportsInputSourceChanges() {
        let center = NotificationCenter()
        let sut = SystemKeyLabelProvider(notificationCenter: center)
        var changes = 0
        sut.onChange = { changes += 1 }
        center.post(name: SystemKeyLabelProvider.inputSourceChanged, object: nil)
        #expect(changes == 1)
    }
}
