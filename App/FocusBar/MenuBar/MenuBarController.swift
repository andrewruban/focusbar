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

    /// How the item draws the timer (app-chrome-settings AC-07). Setting it re-draws at once, in
    /// whatever state the timer is in, so a change from the settings window shows within the spec's
    /// one second without waiting for a tick or a state change (a paused or idle timer has neither).
    /// It changes only what is drawn: `syncTitle` sets the announcement from the state alone.
    var titleFormat: MenuBarTitleFormat {
        didSet { if titleFormat != oldValue { syncTitle() } }
    }

    /// `titleFormat` defaults to today's look so the many tests that build a menu bar for other
    /// reasons need not name one; the production launch passes the stored choice explicitly
    /// (`AppComposition.makeMenuBar`, called from `applicationDidFinishLaunching`).
    init(controller: SessionController, statusBar: NSStatusBar = .system, titleFormat: MenuBarTitleFormat = .default) {
        self.controller = controller
        self.titleFormat = titleFormat
        self.statusItem = statusBar.statusItem(withLength: NSStatusItem.variableLength)
        self.popover = NSPopover()
        popover.behavior = .transient
        didCloseObserver = ObserverToken(NotificationCenter.default.addObserver(
            forName: NSPopover.didCloseNotification, object: popover, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                // However it closed, there is nothing left to watch for.
                self?.endOutsideClickWatch()
                self?.onDidClosePopover?()
            }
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

    /// Starts watching for a mouse press outside the app, and returns what stops the watch.
    /// Settable so a test can stand in for the system-wide monitor and fire it by hand.
    ///
    /// Why the popover needs it: it is `.transient`, which closes it for a click its own app sees.
    /// FocusBar has no Dock icon and is not the active app while the Engineer works elsewhere, so
    /// a click in another app never reaches it and the popover stayed up (fix record
    /// 2026-12-18-popover-stays-open-on-outside-click). A global monitor is told of exactly the
    /// events that go to other apps — a press on FocusBar's own status item or inside the popover
    /// is not one of them.
    var watchOutsideClicks: (_ onClick: @escaping @MainActor () -> Void) -> (() -> Void) = { onClick in
        let monitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { _ in
            // A global monitor's handler is called on the main thread.
            MainActor.assumeIsolated { onClick() }
        }
        return { if let monitor { NSEvent.removeMonitor(monitor) } }
    }

    /// Stops the watch running for the open popover; `nil` while none runs.
    private var stopWatchingOutsideClicks: (() -> Void)?

    /// One watch at most: a start ends whatever was running first.
    private func startOutsideClickWatch() {
        endOutsideClickWatch()
        stopWatchingOutsideClicks = watchOutsideClicks { [weak self] in
            self?.endOutsideClickWatch()
            self?.popover.performClose(nil)
        }
    }

    private func endOutsideClickWatch() {
        stopWatchingOutsideClicks?()
        stopWatchingOutsideClicks = nil
    }

    /// Opens the settings window from the status item's menu. Set by `wirePersistence` once the
    /// window controller exists; until then the menu has no settings item.
    var openSettings: (() -> Void)?

    /// Puts the status item's menu on screen. A settable property because showing a menu runs
    /// AppKit's menu-tracking loop until the menu is dismissed, which a test cannot sit through.
    ///
    /// Production pops the menu up under the button. It is deliberately NOT assigned to
    /// `statusItem.menu`: a status item that has a menu shows it on every click and never sends
    /// its action, which would take the popover away from the primary click.
    lazy var presentContextMenu: (NSMenu) -> Void = { [weak self] menu in
        guard let button = self?.statusItem.button else { return }
        // Just under the button's bottom edge, in the button's own coordinates.
        let bottom = button.isFlipped ? button.bounds.maxY : button.bounds.minY
        let gap: CGFloat = button.isFlipped ? 5 : -5
        menu.popUp(positioning: nil, at: NSPoint(x: button.bounds.minX, y: bottom + gap), in: button)
    }

    static let openMenuItemTitle = "Open FocusBar"
    static let settingsMenuItemTitle = "Settings…"

    /// Whether `event` is the click that asks for the menu rather than the popover: a right
    /// click, or a control-click — the same gesture on a one-button pointer. No event at all (a
    /// programmatic click) is a primary click.
    static func isSecondaryClick(_ event: NSEvent?) -> Bool {
        guard let event else { return false }
        return event.type == .rightMouseUp
            || (event.type == .leftMouseUp && event.modifierFlags.contains(.control))
    }

    /// The menu a secondary click on the status item shows — the way out and the way in that do
    /// not need the popover (fix record 2026-12-18-no-way-to-quit, the owner's follow-up: a menu
    /// on the icon is where a menu-bar app's quit is looked for). Built per click, so it reflects
    /// whether `openSettings` has been wired yet.
    func makeContextMenu() -> NSMenu {
        let menu = NSMenu()
        func add(_ title: String, _ action: Selector) {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self.menuActions
            menu.addItem(item)
        }
        add(Self.openMenuItemTitle, #selector(MenuActions.open))
        if openSettings != nil {
            add(Self.settingsMenuItemTitle, #selector(MenuActions.openSettings))
        }
        menu.addItem(.separator())
        add(PopoverView.quitButtonTitle, #selector(MenuActions.quit))
        return menu
    }

    // MARK: Own-click mark (app-chrome-settings ADR-0006)

    /// Seconds of system uptime. Settable so a test can move time without waiting.
    var now: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }

    /// How long a click's mark answers for an activation that follows it. AppKit activates the app
    /// as the popover (or the menu) takes key, in the same moment as the click; a second is far
    /// longer than that and far shorter than an Engineer clicking the item, then reaching for the
    /// app switcher. A mark whose click activated nothing — FocusBar was already active — expires
    /// rather than swallowing a later, genuine switch-in. A notification click's mark
    /// (`markOwnActivation()`) is read after `AppComposition.activationSettleDelay`, well inside it.
    static let ownClickActivationWindow: TimeInterval = 1.0

    /// Uptime of the last own activation — a click on the item or on a notification — whose mark is
    /// not yet consumed.
    private var ownClickAt: TimeInterval?

    /// Whether a click's mark is waiting — read without consuming it, for a test.
    var hasOwnClickMark: Bool { ownClickAt != nil }

    /// Whether a mark is set and still inside `ownClickActivationWindow` — what
    /// `consumeOwnClickMark()` would answer, without spending it. For a check that runs before the
    /// activation is decided (`AppComposition.refreshLoginItemOnBecomingActive`).
    var hasRecentOwnClickMark: Bool {
        guard let clickedAt = ownClickAt else { return false }
        return now() - clickedAt <= Self.ownClickActivationWindow
    }

    /// Answers, once, whether the activation now being handled came from a click on this item or on
    /// one of FocusBar's notifications (`markOwnActivation()`). With the Dock icon shown, either
    /// click activates FocusBar like a switch-in does, and must not open the settings window
    /// (`ActivationResponse`, ADR-0006 Negative).
    func consumeOwnClickMark() -> Bool {
        defer { ownClickAt = nil }
        guard let clickedAt = ownClickAt else { return false }
        return now() - clickedAt <= Self.ownClickActivationWindow
    }

    /// Marks an activation FocusBar is about to cause itself, so `consumeOwnClickMark()` treats it
    /// as the item's own click. A click on the item marks it; so does a click on one of FocusBar's
    /// notifications, which with the Dock icon shown activates the app as a switch-in would and must
    /// not open the settings window (app-chrome-settings T12; ADR-0006 Negative).
    func markOwnActivation() {
        ownClickAt = now()
    }

    /// What a click on the status item does: the menu for a secondary click, the popover
    /// otherwise. Either way the click is marked first — before the popover or the menu takes key
    /// and so before the activation it causes — see `consumeOwnClickMark()`.
    func handleClick(isSecondary: Bool) {
        markOwnActivation()
        guard isSecondary else {
            togglePopover()
            return
        }
        // An open popover would stay up behind the menu; it is `.transient`, and a click on the
        // status item is not one it closes for.
        if popover.isShown { popover.performClose(nil) }
        presentContextMenu(makeContextMenu())
    }

    /// The target of the menu's items. Held here for the controller's lifetime, because an
    /// `NSMenuItem`'s `target` is not a strong reference.
    private lazy var menuActions = MenuActions(owner: self)

    @MainActor
    private final class MenuActions: NSObject {
        private weak var owner: MenuBarController?
        init(owner: MenuBarController) { self.owner = owner }
        @objc func open() {
            guard let owner, !owner.popover.isShown else { return }
            owner.togglePopover()
        }
        @objc func openSettings() { owner?.openSettings?() }
        @objc func quit() { owner?.quitApp() }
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

    /// The size the popover will be shown at. Exists so a test can see that a click sized the
    /// popover to its content before showing it.
    var popoverContentSize: NSSize { popover.contentSize }

    /// The hosted content's actual `NSView` tree, laid out — so a test can locate a real,
    /// AppKit-rendered control (e.g. the "Settings…" `NSButton` SwiftUI's `Button` produces) and
    /// drive it directly, rather than invoking the composed closure a level above the view that
    /// would actually receive the click (review round 5, NEW-1a).
    var popoverContentView: NSView? {
        guard let content = popover.contentViewController else { return nil }
        content.view.layoutSubtreeIfNeeded()
        return content.view
    }

    /// Push the current state's monospaced attributed title (T5), in `titleFormat`, onto the
    /// status-item button, plus the VoiceOver label and value (sad §8). The value names the phase
    /// and the time and takes no format (`TitleFormatter.accessibilityValue(for:)`), so time only
    /// and icon only cost a VoiceOver user nothing (app-chrome-settings AC-08).
    func syncTitle() {
        guard let button = statusItem.button else { return }
        button.attributedTitle = TitleFormatter.attributedTitle(for: controller.state, format: titleFormat)
        button.setAccessibilityLabel("FocusBar timer")
        button.setAccessibilityValue(TitleFormatter.accessibilityValue(for: controller.state))
    }

    private func configureButton() {
        guard let button = statusItem.button else { return }
        button.target = self
        button.action = #selector(statusItemClicked)
        // A button sends its action for a left mouse-up only unless told otherwise; without the
        // right one AppKit never tells this controller about a secondary click.
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    /// The button's action. Which click it was is read from the event AppKit is dispatching.
    @objc private func statusItemClicked() {
        handleClick(isSecondary: Self.isSecondaryClick(NSApp.currentEvent))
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

    private func togglePopover() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            onWillShowPopover?()
            sizePopoverToContent()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            startOutsideClickWatch()
        }
    }

    /// Gives the popover its content's current size before it is shown.
    ///
    /// `NSPopover` places itself for the size it last had. Content that became shorter while the
    /// popover was closed — the focus form giving way to a running focus's controls — left it
    /// placed for the old height; it then shrank to the content keeping its BOTTOM edge, so its
    /// top dropped away from the menu bar by the difference (fix record
    /// 2026-12-18-popover-opens-below-menu-bar; measured outside the app, 190 pt for a 190 pt
    /// shrink). After `onWillShowPopover`, so a change that hook makes is counted. Resizes while
    /// the popover is shown were measured to keep its top edge and need nothing here.
    private func sizePopoverToContent() {
        guard let content = popover.contentViewController else { return }
        content.view.layoutSubtreeIfNeeded()
        popover.contentSize = content.view.fittingSize
    }
}
