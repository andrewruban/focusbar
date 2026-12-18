import AppKit
import SwiftUI
import Observation
import FocusCore

/// The AppKit menu-bar plumbing (ADR-0003): owns an `NSStatusItem` whose button renders the
/// `TitleFormatter` attributed title bound to the observed `SessionController` state (AC-05), and an
/// `NSPopover` that hosts the SwiftUI popover via `NSHostingController`. The concrete popover content
/// is injected in T9. Confined to `@MainActor` — all engine + UI access on one actor (contract §4).
@MainActor
final class MenuBarController {

    let statusItem: NSStatusItem

    private let controller: SessionController
    private let popover: NSPopover

    /// Called just before the popover opens (session-persistence, T12). `NSPopover` keeps its
    /// hosted SwiftUI content alive across show/close cycles, so `.task`/`.onAppear` on that
    /// content is not a reliable "the popover is about to open" signal for anything after the
    /// first open — this explicit hook is. Fire-and-forget is acceptable: the pending-notice read
    /// is ~0.2 ms (T3's benchmark) and the banner updates reactively via `@Observable` the moment
    /// it resolves, well before the Engineer can react to the popover appearing.
    var onWillShowPopover: (() -> Void)?

    /// Called after the popover has closed, however it was closed — the status item, a click
    /// outside (the popover is `.transient`), or Escape (today-worklog T12). Fired from
    /// `NSPopover.didCloseNotification` for this controller's own popover. A test posts that
    /// notification for `popoverNotificationObject` and sees this hook run; no test observes a real
    /// close, because the test host cannot show a popover — that AppKit posts the notification when
    /// one closes is taken from its documentation.
    var onDidClosePopover: (() -> Void)?
    private var didCloseObserver: ObserverToken?

    /// Removes its observer when it is released, which is when this controller is. A separate
    /// object because this class is main-actor isolated and its own `deinit` is not, so the
    /// `deinit` cannot read the token to remove it.
    private final class ObserverToken {
        private let token: NSObjectProtocol
        init(_ token: NSObjectProtocol) { self.token = token }
        deinit { NotificationCenter.default.removeObserver(token) }
    }

    /// The object AppKit posts this controller's popover notifications with. Exposed, like
    /// `popoverContentView`, so a test can post `NSPopover.didCloseNotification` exactly as AppKit
    /// addresses it and prove the observer reaches `onDidClosePopover`.
    var popoverNotificationObject: AnyObject { popover }

    init(controller: SessionController, statusBar: NSStatusBar = .system) {
        self.controller = controller
        self.statusItem = statusBar.statusItem(withLength: NSStatusItem.variableLength)
        self.popover = NSPopover()
        popover.behavior = .transient
        didCloseObserver = ObserverToken(NotificationCenter.default.addObserver(
            forName: NSPopover.didCloseNotification, object: popover, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.onDidClosePopover?() }
        })

        configureButton()
        syncTitle()
        observeState()
    }

    /// What the popover's Quit control does. A settable property — the shape
    /// `SettingsWindowController.activateApp` already has — so a test can observe a real click on
    /// the hosted control without ending the test host. `terminate` goes through
    /// `applicationShouldTerminate`, i.e. the same flush-before-exit path ⌘Q takes.
    var quitApp: () -> Void = { NSApp.terminate(nil) }

    /// The closure the composition hands to `PopoverView.onQuit`. It reads `quitApp` when it is
    /// called, not when it is built, so replacing `quitApp` later still takes effect.
    var quitAction: () -> Void {
        { [weak self] in self?.quitApp() }
    }

    /// Host a SwiftUI view as the popover's content (type-erased so the popover isn't generic).
    func setPopoverContent(_ view: some View) {
        popover.contentViewController = NSHostingController(rootView: AnyView(view))
    }

    /// True once `setPopoverContent` has hosted a SwiftUI view via `NSHostingController`.
    var isPopoverHosted: Bool { popover.contentViewController is NSHostingController<AnyView> }

    /// Fitting height of the currently hosted popover content, or `nil` if nothing is hosted.
    ///
    /// Exists so a test can tell WHICH content is installed: the content is type-erased through
    /// `AnyView`, so the persistence-aware `PopoverView` and the plain one are indistinguishable by
    /// type — but only the former can render a notice banner, and that shows up as height.
    var popoverContentHeight: CGFloat? {
        guard let content = popover.contentViewController else { return nil }
        content.view.layoutSubtreeIfNeeded()
        return content.view.fittingSize.height
    }

    /// The hosted content's actual `NSView` tree, laid out — so a test can locate a real,
    /// AppKit-rendered control (e.g. the "Settings…" `NSButton` SwiftUI's `Button` produces) and
    /// drive it directly, rather than invoking the composed closure a level above the view that
    /// would actually receive the click (review round 5, NEW-1a).
    var popoverContentView: NSView? {
        guard let content = popover.contentViewController else { return nil }
        content.view.layoutSubtreeIfNeeded()
        return content.view
    }

    /// Push the current state's monospaced attributed title (T5) onto the status-item button, plus a
    /// basic VoiceOver label/value so the timer is accessible (sad §8).
    func syncTitle() {
        guard let button = statusItem.button else { return }
        button.attributedTitle = TitleFormatter.attributedTitle(for: controller.state)
        button.setAccessibilityLabel("FocusBar timer")
        button.setAccessibilityValue(TitleFormatter.timeText(for: controller.state))
    }

    private func configureButton() {
        guard let button = statusItem.button else { return }
        button.target = self
        button.action = #selector(togglePopover)
    }

    /// Re-arm an Observation tracking so the title refreshes imperatively whenever `state` changes
    /// (ADR-0003 neutral consequence). Each fire re-registers, since tracking is single-shot.
    private func observeState() {
        withObservationTracking {
            _ = controller.state
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.syncTitle()
                self?.observeState()
            }
        }
    }

    @objc private func togglePopover() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            onWillShowPopover?()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
    }
}
