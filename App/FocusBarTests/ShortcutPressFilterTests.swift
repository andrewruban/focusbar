import Foundation
import Testing
@testable import FocusBar

/// global-hotkeys T1 — the two shortcuts' physical keys (spec AC-06, AC-15) and what counts as a
/// press (AC-05; SAD §8 "What counts as a press").
@Suite("Global shortcuts and the press filter")
struct ShortcutPressFilterTests {

    @Test("each shortcut is a fixed physical key with Control, Option and Command")
    func physicalKeys() {
        // The US-P and US-F positions: virtual key codes are layout-independent, which is what
        // keeps a shortcut working after an input-source switch (AC-15).
        #expect(GlobalShortcut.startPause.keyCode == 0x23)
        #expect(GlobalShortcut.finish.keyCode == 0x03)
        for shortcut in GlobalShortcut.allCases {
            #expect(shortcut.modifiers == [.control, .option, .command])
        }
        #expect(GlobalShortcut.startPause.usLetter == "P")
        #expect(GlobalShortcut.finish.usLetter == "F")
    }

    @Test("a held combination is one press, whatever repeats arrive while it is down")
    func repeatsAreNotPresses() {
        var filter = ShortcutPressFilter()
        let t0 = ContinuousClock.now
        #expect(filter.keyDown(.finish, at: t0) == ShortcutPress(shortcut: .finish, at: t0))
        #expect(filter.keyDown(.finish, at: t0 + .milliseconds(500)) == nil)
        #expect(filter.keyDown(.finish, at: t0 + .milliseconds(530)) == nil)
        filter.keyUp(.finish)
        let t1 = t0 + .milliseconds(900)
        #expect(filter.keyDown(.finish, at: t1) == ShortcutPress(shortcut: .finish, at: t1))
    }

    @Test("the two shortcuts are tracked separately")
    func independentShortcuts() {
        var filter = ShortcutPressFilter()
        let t0 = ContinuousClock.now
        #expect(filter.keyDown(.finish, at: t0) != nil)
        // Start/pause going down while finish is still held is its own press.
        #expect(filter.keyDown(.startPause, at: t0 + .milliseconds(10)) != nil)
        filter.keyUp(.startPause)
        // Finish is still down: another finish key-down is a repeat.
        #expect(filter.keyDown(.finish, at: t0 + .milliseconds(20)) == nil)
    }

    @Test("releasing everything clears the held state")
    func reset() {
        var filter = ShortcutPressFilter()
        let t0 = ContinuousClock.now
        _ = filter.keyDown(.startPause, at: t0)
        filter.releaseAll()
        #expect(filter.keyDown(.startPause, at: t0 + .milliseconds(5)) != nil)
    }
}
