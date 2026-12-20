import AppKit
import SwiftUI

/// The welcome's window (first-run-onboarding SAD §5): the page at its own size, Return and Escape,
/// closing as Skip, shown with activation and brought forward on request.
///
/// It is the one window FocusBar opens on its own (spec §1, narrowing app-chrome-settings AC-06b);
/// `WelcomePresenter` decides when. The activation is injectable, as in `SettingsWindowController`,
/// so no test activates the test host.
@MainActor
final class WelcomeWindowController: NSObject, NSWindowDelegate {
    private(set) var window: WelcomeWindow?
    let model: WelcomeModel

    /// Brings FocusBar in front of other apps — an agent app's window otherwise opens behind the
    /// app the Engineer was in (spec AC-01, AC-08).
    var activateApp: () -> Void = { NSApp.activate(ignoringOtherApps: true) }

    /// Set while the window's own close button is closing it, so the presenter's `close()` — called
    /// from inside that same close, through the model's ending — does not close it a second time.
    private var isClosingFromWindow = false

    init(model: WelcomeModel) {
        self.model = model
        super.init()
    }

    /// Whether the welcome is on screen — what the activation rule's `welcomeIsOpen` reads.
    var isOpen: Bool { window?.isVisible == true }

    /// Shows the welcome in front of other apps, with the keyboard focus in it (spec AC-01). The
    /// window is built once and reused.
    func show() {
        if let window {
            window.makeKeyAndOrderFront(nil)
            activateApp()
            return
        }
        let hosting = NSHostingController(rootView: WelcomeWindowLayout.sized(AnyView(WelcomeView(model: model))))
        let newWindow = WelcomeWindow(contentViewController: hosting)
        newWindow.title = WelcomeView.title
        newWindow.styleMask = [.titled, .closable]
        newWindow.delegate = self
        newWindow.isReleasedWhenClosed = false
        newWindow.onReturn = { [weak model] in Task { await model?.start() } }
        newWindow.onEscape = { [weak model] in model?.skip() }
        newWindow.center()
        window = newWindow
        newWindow.makeKeyAndOrderFront(nil)
        activateApp()
    }

    /// Brings an open welcome back in front, its choices as they were (spec AC-08). Nothing before
    /// it is shown.
    func bringToFront() {
        guard let window, window.isVisible else { return }
        window.makeKeyAndOrderFront(nil)
        activateApp()
    }

    /// Closes the window once the welcome has ended. Ends nothing itself.
    func close() {
        guard !isClosingFromWindow else { return }
        window?.close()
    }

    /// Coming back to the welcome re-reads the notifications row: a focus started from the popover
    /// while the welcome is open spends the one-shot request and macOS asks (spec AC-04), so the row
    /// read at opening would still offer a button that can no longer ask (review 2026-12-20, F3).
    /// Never asks; only reads.
    func windowDidBecomeKey(_ notification: Notification) {
        Task { [model] in await model.loadNotificationState() }
    }

    /// The close button, or the close command: Skip (spec AC-03).
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        isClosingFromWindow = true
        defer { isClosingFromWindow = false }
        model.skip()
        return true
    }
}

/// The welcome's window: Return starts and Escape skips, whatever control has the focus — the page
/// has no text field to claim either key. The SwiftUI buttons also carry `.keyboardShortcut`, for
/// the default button's look; whichever handler a key press reaches first, the model ends once.
final class WelcomeWindow: NSWindow {
    var onReturn: (() -> Void)?
    var onEscape: (() -> Void)?
    /// Whether the window is key — `isKeyWindow`, injectable because the test host may or may not
    /// make a window key, depending on whether its app happens to be active, so a test sets each
    /// answer rather than relying on the host's.
    var isKeyForKeys: (NSWindow) -> Bool = { $0.isKeyWindow }

    /// Return or the keypad's Enter, with no modifier — only while this window is key. AppKit can
    /// offer a key equivalent to windows other than the key one, and the settings window may be
    /// key with the welcome open (spec AC-12): a Return committing a minutes field there must not
    /// start the welcome, nor — through the hosted page's `.keyboardShortcut`s, which `super`
    /// would reach — an Escape skip it (review 2026-12-20, F1). Not key: nothing here handles it.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard isKeyForKeys(self) else { return false }
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if event.type == .keyDown, modifiers.isEmpty, Self.returnKeyCodes.contains(event.keyCode) {
            onReturn?()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    /// Escape reaches here through the responder chain when nothing in the page handles it.
    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }

    /// Return and the keypad's Enter.
    static let returnKeyCodes: Set<UInt16> = [0x24, 0x4C]
}
