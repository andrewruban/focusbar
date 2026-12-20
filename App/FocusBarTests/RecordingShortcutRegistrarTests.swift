import Testing
import Foundation
@testable import FocusBar

/// T5 — the recording registrar every shortcut-controller test drives (global-hotkeys ADR-0001):
/// it must grant, refuse or report a system-shortcut clash per shortcut, hold only what it granted,
/// and deliver raw key events.
@MainActor
@Suite("Recording shortcut registrar")
struct RecordingShortcutRegistrarTests {

    @Test("grants by default, refuses or clashes per shortcut, and holds only what it granted")
    func outcomesPerShortcut() {
        let sut = RecordingShortcutRegistrar()
        sut.outcomes[.finish] = .refusedBySystem
        #expect(sut.claim(.startPause) == .available)
        #expect(sut.claim(.finish) == .refusedBySystem)
        #expect(sut.held == [.startPause])

        sut.outcomes[.startPause] = .clashesWithSystemShortcut
        sut.release(.startPause)
        #expect(sut.claim(.startPause) == .clashesWithSystemShortcut)
        #expect(sut.held.isEmpty)
        #expect(sut.claimCount == 3)
    }

    @Test("a second claim of a held shortcut keeps one hold; release frees it")
    func claimIsIdempotent() {
        let sut = RecordingShortcutRegistrar()
        _ = sut.claim(.finish)
        _ = sut.claim(.finish)
        #expect(sut.held == [.finish])
        sut.release(.finish)
        sut.release(.finish)
        #expect(sut.held.isEmpty)
    }

    @Test("raw events reach the handler only for a held shortcut")
    func emitsEventsForHeldShortcuts() {
        let sut = RecordingShortcutRegistrar()
        var received: [ShortcutKeyEvent] = []
        sut.onEvent = { received.append($0) }
        let now = ContinuousClock.now
        _ = sut.claim(.startPause)
        sut.emit(.down(.startPause, at: now))
        sut.emit(.down(.finish, at: now))   // not held: the service would never deliver it
        sut.emit(.up(.startPause))
        #expect(received == [.down(.startPause, at: now), .up(.startPause)])
    }
}
