import AppKit
import SwiftUI
import FocusCore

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
    /// Bounds `commitOrTimeout` — injectable (mirrors `AppComposition.terminate`'s own
    /// `restoreTimeout` parameter) so a test can exercise the timeout path without a real 5s wait.
    /// Defaults to the same constant `terminate` bounds its restore wait with (review round 7, R7-6).
    private let commitTimeout: Duration

    /// Mirrors `MenuBarController.onWillShowPopover` (review round 4, F15): called just before
    /// `show()` opens or brings forward the window, so a notice that became pending while the
    /// window was closed is picked up rather than showing whatever was pending at construction
    /// time. Fire-and-forget for the same reason the popover's hook is — the pending-notice read is
    /// cheap and `SettingsView` re-renders reactively via `@Observable` the moment it resolves.
    var onWillShow: (() -> Void)?

    /// Injectable activation hook (review round 11, R11-5), defaulting to the real
    /// `NSApp.activate`. `show()`'s two branches (first-show, reuse) each call this once — a test
    /// asserting `NSApp.isActive` after the fact cannot tell which branch actually activated,
    /// since `isActive` is process-global and stays `true` once ANY earlier test in the same run
    /// has activated the app; counting invocations of this closure isolates each branch instead.
    ///
    /// Corrected twice over (review round 13, R13-8; round 14, R14-2): round 12 claimed emptying
    /// the default body (`{ }`) leaves the whole gate green — false, round 13 found it caught,
    /// via `SettingsWindowControllerTests.windowBecomesKeyOnShow`'s `isKeyWindow` assertion, but
    /// only INDIRECTLY through a suite-ordering dependency (earlier tests' use of this same default
    /// closure priming the process's activation state). Round 14 found that mechanism itself
    /// unreliable even at full-suite scope — not merely order-dependent, but genuinely flaky in
    /// this headless test host — and removed `isKeyWindow` from that test entirely (see its own doc
    /// comment). With it gone, this default value's own body is honestly UNTESTED: `activateCount`
    /// there only proves SOME closure is invoked once per `show()` branch, never that the DEFAULT
    /// one specifically still wires to a real `NSApp.activate`. Accepted explicitly, current state
    /// (R12-11's original coverage-gap framing, now true without qualification): production is not
    /// overridden anywhere (`FocusBarApp.swift`'s `wirePersistence` constructs
    /// `SettingsWindowController` with only the `settingsController`/`commitTimeout` arguments), so
    /// the real activation genuinely runs — a narrow gap in the test, not in the app's behavior.
    var activateApp: () -> Void = { NSApp.activate(ignoringOtherApps: true) }

    /// Resyncs the hosted content's own form-field text (and clears any stale inline error) before
    /// a REUSED window is brought forward (round 6, RD6-11): `makeContent()` below runs only once,
    /// on the window's first `show()` — on every later `show()` the SAME `SettingsView`/
    /// `SettingsFormModel` instance is reused, so a value the Engineer typed but never validly
    /// committed on a PRIOR visit (left sitting in the field with its inline error) would otherwise
    /// still be showing on the NEXT visit, even though the stored rhythm itself was never touched.
    /// `nil` by default so tests that don't wire a model need no stub — mirrors `onWillShow`'s shape.
    var resyncContent: (() -> Void)?

    init(
        settingsController: SettingsController,
        commitTimeout: Duration = AppComposition.terminateRestoreTimeout,
        content: @escaping () -> AnyView
    ) {
        self.settingsController = settingsController
        self.commitTimeout = commitTimeout
        self.makeContent = content
        super.init()
    }

    var hasWindow: Bool { window != nil }

    /// The width the window lays its content out at.
    static let contentWidth: CGFloat = 340

    /// `content` at a definite width and its own height — what `show()` hosts.
    ///
    /// A window created around a hosting controller takes the smallest size the hosted content
    /// accepts, and a `Text` gives all of its width up. Hosted as it came, the settings content
    /// opened about a hundred points wide in the real app: field labels gone, toggle titles cut
    /// short (fix record 2026-12-18-settings-window-collapsed). The size is set here, where the
    /// window is, and not inside `SettingsView`: the view stays measurable at any width, which is
    /// what its render-site tests compare. A fixed width rather than the content's ideal one,
    /// because the ideal width is that of the longest line and the notes are sentences.
    static func sized(_ content: AnyView) -> AnyView {
        AnyView(
            content
                .frame(width: contentWidth, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        )
    }

    /// Opens the window, or brings the existing one forward — never a second window (AC-01b).
    func show() {
        hasSurfacedCommitFailureSinceOpen = false
        onWillShow?()
        if let window {
            resyncContent?()
            window.makeKeyAndOrderFront(nil)
            activateApp()
            return
        }
        let hosting = NSHostingController(rootView: Self.sized(makeContent()))
        let newWindow = NSWindow(contentViewController: hosting)
        newWindow.title = "Settings"
        newWindow.delegate = self
        // Reused, not recreated, on the next `show()` — a plain close would otherwise deallocate
        // it (the default `isReleasedWhenClosed: true`), defeating the singleton guarantee above.
        newWindow.isReleasedWhenClosed = false
        window = newWindow
        newWindow.makeKeyAndOrderFront(nil)
        activateApp()
    }

    /// Puts an already-open window back in front without the `show()` side effects — no
    /// `onWillShow`, no `resyncContent` — so an edit in progress is not replaced. For a change of
    /// the Dock presentation (app-chrome-settings spec AC-05: "the settings window stays open and in
    /// front"); with no window it does nothing, since that change can only be made from the window.
    func bringToFront() {
        guard let window, window.isVisible else { return }
        window.makeKeyAndOrderFront(nil)
        activateApp()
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

    /// True once THIS window-visit's close attempt has already failed and shown
    /// `.settingsWriteFailure` (AC-10 — "tells the Engineer plainly"). A persistently non-durable
    /// store (`isStoreDurable` is set once at composition and never recovers) previously made
    /// `commitSettings` return `false` forever, so `windowShouldClose` refused every subsequent
    /// close attempt too — the window became permanently unclosable, violating AC-11 ("the app
    /// does not block") on the exact launch that AC-11 exists to describe (review round 4, F1,
    /// found independently by three reviewers). Once the Engineer has seen the failure once, a
    /// close attempt carrying the SAME staged settings as the failed one is let through WITHOUT
    /// retrying the commit — retrying against a store already known to be failing would only fail
    /// again and inflate `consecutiveSettingsWriteFailures` once per close attempt rather than once
    /// per genuine write. A close attempt carrying DIFFERENT staged settings re-arms this flag and
    /// gets its own attempt instead (review round 5, NEW-1): without that, a second, genuinely
    /// different edit made after the first failure was silently discarded — no write, no in-memory
    /// apply, no notice, violating AC-11's "the rhythm can still be edited". Reset in `show()` so a
    /// fresh visit (and any edit made during it) gets its own first kept-open attempt.
    private var hasSurfacedCommitFailureSinceOpen = false

    /// The staged settings the last (successful or failed) commit attempt actually carried —
    /// compared against `settingsController.stagedSettings` on a repeat close attempt to tell "the
    /// Engineer edited again since the failure" from "nothing changed, this is a repeat ⌘W"
    /// (review round 5, NEW-1). `nil` until the first attempt.
    private var lastAttemptedStagedSettings: AppSettings?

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
        if hasSurfacedCommitFailureSinceOpen {
            // The Engineer has already been told this visit's write did not persist — see
            // `hasSurfacedCommitFailureSinceOpen`'s doc above. If nothing has been edited since,
            // let this attempt close for real rather than retrying a commit against a store
            // already known to be failing. If the staged settings DID change, this is a genuinely
            // new edit that has never had its own attempt — re-arm and fall through to give it one
            // (review round 5, NEW-1).
            if settingsController.stagedSettings == lastAttemptedStagedSettings { return true }
            hasSurfacedCommitFailureSinceOpen = false
        }
        guard !isCommittingClose else { return false }
        isCommittingClose = true
        lastAttemptedStagedSettings = settingsController.stagedSettings
        pendingCloseCommit = Task { @MainActor [settingsController, commitTimeout, weak self] in
            let succeeded = await Self.commitOrTimeout(settingsController, timeout: commitTimeout)
            self?.isCommittingClose = false
            if succeeded {
                // `NSWindow.close()` does NOT re-invoke `windowShouldClose(_:)` (only
                // `performClose(_:)`, the user-facing action, does that round trip through the
                // delegate) — confirmed by mutation (review round 4, F12): an earlier
                // `allowProgrammaticClose` re-entrancy guard here, justified by a comment claiming
                // the opposite, was provably dead code. Calling `close()` directly is safe as-is.
                self?.window?.close()
            } else {
                self?.hasSurfacedCommitFailureSinceOpen = true
            }
        }
        return false
    }

    /// Races `commitOnClose()` against `AppComposition.terminateRestoreTimeout` (review round 7,
    /// R7-6). Without a bound, a settings write that never resolves — the same premise `terminate`
    /// already treats as real for the launch read (round 5, F56) and `flushBeforeExit()` — left
    /// `windowShouldClose` waiting forever: `isCommittingClose` never clears, so no SECOND close
    /// attempt can even get the chance `hasSurfacedCommitFailureSinceOpen` exists to give it — a
    /// hang-shaped sibling of F1's original "permanently unclosable window" bug, this time with no
    /// failure ever surfacing to unblock a retry. A timeout is treated exactly like a `false`
    /// result: not durable, so the Engineer sees the same failure notice a fast rejection would
    /// show, and the window stays open rather than closing on unconfirmed data. Reuses the SAME
    /// constant `terminate` bounds its own restore wait with, rather than inventing a second timeout
    /// value to keep in sync.
    ///
    /// Built on two independent `Task`s racing into a shared `FirstResumeWins` (rather than
    /// `withTaskGroup`, which the Swift 6 region-based isolation checker cannot verify here when one
    /// child task is `@MainActor`-isolated and the other isn't) — the same "first writer wins, the
    /// loser's write is silently ignored" idiom `App/FocusBarTests`' `CancellableLatch` already uses
    /// for cancellation. Whichever side loses keeps running to completion in the background rather
    /// than being torn down: the underlying SwiftData write is blocking I/O Swift's cooperative
    /// cancellation cannot interrupt anyway (the same caveat `terminateRestoreTimeout`'s own doc
    /// already states), so there is nothing an explicit cancel would actually stop.
    private static func commitOrTimeout(_ settingsController: SettingsController, timeout: Duration) async -> Bool {
        await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            let winner = FirstResumeWins(continuation: continuation)
            Task { @MainActor in
                let succeeded = await settingsController.commitOnClose()
                await winner.resume(with: succeeded)
            }
            Task { @MainActor in
                try? await Task.sleep(for: timeout)
                // Only tell the coordinator when THIS side actually won the race (review round 9,
                // R9-1) — `resume(with:)` reports whether it took the continuation. Round 8's fix
                // called this unconditionally, so a write that had already succeeded still raised
                // AC-10's failure notice once `timeout` elapsed, and a genuine failure was counted
                // twice (once here, once by `commitSettings` itself).
                let timedOut = await winner.resume(with: false)
                if timedOut {
                    settingsController.onCommitTimeout?()
                }
            }
        }
    }
}

/// Resumes a continuation with whichever of two racing results arrives first; every later call is
/// a silent no-op (review round 7, R7-6 — `SettingsWindowController.commitOrTimeout`'s race).
private actor FirstResumeWins {
    private var continuation: CheckedContinuation<Bool, Never>?
    init(continuation: CheckedContinuation<Bool, Never>) { self.continuation = continuation }
    /// Returns whether THIS call actually resumed the continuation (review round 9, R9-1) — the
    /// caller uses that to know whether it was the side that won the race, distinct from the value
    /// being resumed with.
    @discardableResult
    func resume(with value: Bool) -> Bool {
        guard let continuation else { return false }
        self.continuation = nil
        continuation.resume(returning: value)
        return true
    }
}
