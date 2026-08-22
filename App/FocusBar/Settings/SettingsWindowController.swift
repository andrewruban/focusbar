import AppKit
import SwiftUI

/// Owns the app's first real window (CONTEXT.md "Settings window", ADR-0001): a singleton
/// `NSWindow` hosting SwiftUI content via `NSHostingController<AnyView>`, exactly mirroring how
/// `MenuBarController` hosts `PopoverView` inside its `NSPopover`. FocusBar is otherwise a
/// menu-bar-only agent with no main window, so this window's lifecycle — opening without a Dock
/// icon, taking focus, reusing itself on a repeat invocation, committing on close — is itself
/// specified behaviour (AC-01b).
@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {

    private(set) var window: NSWindow?
    private let settingsController: SettingsController
    private let makeContent: () -> AnyView

    init(settingsController: SettingsController, content: @escaping () -> AnyView) {
        self.settingsController = settingsController
        self.makeContent = content
        super.init()
    }

    var hasWindow: Bool { window != nil }

    /// Opens the window, or brings the existing one forward — never a second window (AC-01b).
    func show() {
        if let window {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let hosting = NSHostingController(rootView: makeContent())
        let newWindow = NSWindow(contentViewController: hosting)
        newWindow.title = "Settings"
        newWindow.delegate = self
        // Reused, not recreated, on the next `show()` — a plain close would otherwise deallocate
        // it (the default `isReleasedWhenClosed: true`), defeating the singleton guarantee above.
        newWindow.isReleasedWhenClosed = false
        window = newWindow
        newWindow.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// The close-commit's own handle, retained (not fire-and-forget) so `AppComposition.terminate`
    /// can await it before `flushBeforeExit()` — previously discarded, so a close-settings-then-⌘Q
    /// could quit before this write ever ran, silently losing the edit (review 2026-08-22, F12).
    ///
    /// **The durability boundary is the window CLOSING, not the app quitting** (CONTEXT.md
    /// "Commit-on-close"; AC-01b) — `terminate` awaits this handle only once `windowWillClose` has
    /// actually produced one. A ⌘Q while the settings window is STILL OPEN commits nothing: staged,
    /// uncommitted edits in an open window are discarded at quit exactly as AC-01b implies by
    /// scoping "commit-on-close edits" to the close action, never to quit. This is a deliberate
    /// consequence of the boundary, not an oversight (review round 2, G13 — flagged as an
    /// undocumented hole; documented here rather than changed, since forcing a commit from
    /// `terminate` would let staged-but-not-yet-validated field text bypass the window's own
    /// AC-03/AC-04 inline validation).
    private(set) var pendingCloseCommit: Task<Void, Never>?

    /// Commit-on-close (AC-01b: "closing it returns the app to ordinary menu-bar-only operation
    /// with any commit-on-close edits already in force"). Detached, since `windowWillClose` itself
    /// is synchronous and `commitOnClose()` is not — but the handle is kept, unlike a bare
    /// fire-and-forget `Task`, precisely so quit-time code has something to wait on.
    ///
    /// AppKit delivers this once per genuine close (there is one window, reused rather than
    /// recreated — `show()`'s `isReleasedWhenClosed = false`), so overwriting any prior handle here
    /// is safe: by the time a SECOND close could occur, the window was reopened via `show()` first,
    /// meaning the Engineer already saw whatever the first close committed.
    func windowWillClose(_ notification: Notification) {
        pendingCloseCommit = Task { @MainActor [settingsController] in
            await settingsController.commitOnClose()
        }
    }
}
