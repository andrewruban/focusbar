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
        hasSurfacedCommitFailureSinceOpen = false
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
    /// "Commit-on-close"; AC-01b) — `terminate` awaits this handle only once `windowShouldClose`
    /// has actually produced one. A ⌘Q while the settings window is STILL OPEN commits nothing:
    /// staged, uncommitted edits in an open window are discarded at quit exactly as AC-01b implies
    /// by scoping "commit-on-close edits" to the close action, never to quit. This is a deliberate
    /// consequence of the boundary, not an oversight (review round 2, G13 — flagged as an
    /// undocumented hole; documented here rather than changed, since forcing a commit from
    /// `terminate` would let staged-but-not-yet-validated field text bypass the window's own
    /// AC-03/AC-04 inline validation).
    private(set) var pendingCloseCommit: Task<Void, Never>?

    /// True while a close attempt's commit is in flight — guards against a second close request
    /// (e.g. a repeated ⌘W) spawning a second overlapping commit before the first resolves.
    private var isCommittingClose = false

    /// True only for the instant `windowShouldClose` calls `window.close()` on ITSELF after a
    /// successful commit — `close()` synchronously re-invokes this same delegate method, and
    /// without this flag that second call would see `isCommittingClose` already reset to `false`
    /// and spawn a SECOND, redundant commit before the window actually finishes closing.
    private var allowProgrammaticClose = false

    /// True once THIS window-visit's close attempt has already failed and shown
    /// `.settingsWriteFailure` (AC-10 — "tells the Engineer plainly"). A persistently non-durable
    /// store (`isStoreDurable` is set once at composition and never recovers) previously made
    /// `commitSettings` return `false` forever, so `windowShouldClose` refused every subsequent
    /// close attempt too — the window became permanently unclosable, violating AC-11 ("the app
    /// does not block") on the exact launch that AC-11 exists to describe (review round 4, F1,
    /// found independently by three reviewers). Once the Engineer has seen the failure once, a
    /// second close attempt is let through WITHOUT retrying the commit — retrying against a store
    /// already known to be failing would only fail again and inflate `consecutiveSettingsWriteFailures`
    /// once per close attempt rather than once per genuine write. Reset in `show()` so a fresh
    /// visit (and any edit made during it) gets its own first kept-open attempt.
    private var hasSurfacedCommitFailureSinceOpen = false

    /// Commit-on-close (AC-01b: "closing it returns the app to ordinary menu-bar-only operation
    /// with any commit-on-close edits already in force"), gated on the write's own outcome (review
    /// round 3, H15): `NSWindowDelegate`'s `windowWillClose` notification fires only AFTER AppKit
    /// has already committed to closing, too late to keep the window open on a failed write — so
    /// this uses the QUERY form, `windowShouldClose(_:)`, and — on the FIRST attempt of a
    /// visit — always answers `false` synchronously (the commit is async), deciding for itself via
    /// `window.close()` once the result is known: on success, close for real; on failure, leave the
    /// window open with `SettingsView`'s own notice surface now showing `.settingsWriteFailure` —
    /// AC-10's "tells the Engineer plainly" at the moment the failure happens, not whenever the
    /// popover next opens. A SECOND attempt after that failure answers `true` immediately without
    /// retrying — see `hasSurfacedCommitFailureSinceOpen`'s doc (AC-11, review round 4, F1).
    ///
    /// AppKit calls this once per genuine close attempt (there is one window, reused rather than
    /// recreated — `show()`'s `isReleasedWhenClosed = false`); `isCommittingClose` guards a second
    /// concurrent attempt (a repeated ⌘W) from spawning an overlapping commit.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if allowProgrammaticClose { return true }
        // The Engineer has already been told this visit's write did not persist — see
        // `hasSurfacedCommitFailureSinceOpen`'s doc above. Let this attempt close for real rather
        // than retrying a commit against a store already known to be failing.
        if hasSurfacedCommitFailureSinceOpen { return true }
        guard !isCommittingClose else { return false }
        isCommittingClose = true
        pendingCloseCommit = Task { @MainActor [settingsController, weak self] in
            let succeeded = await settingsController.commitOnClose()
            self?.isCommittingClose = false
            if succeeded {
                self?.allowProgrammaticClose = true
                self?.window?.close()
                self?.allowProgrammaticClose = false
            } else {
                self?.hasSurfacedCommitFailureSinceOpen = true
            }
        }
        return false
    }
}
