import AppKit
import FocusCore

/// App-wide launch configuration. The MVP is a **menu-bar-only agent** (spec §8): `.accessory`
/// activation policy + `LSUIElement` in `Info.plist` ⇒ a status-item presence with no Dock icon
/// and no default main window. Kept as a named constant so the scaffold smoke test can assert the
/// agent posture without launching the app.
enum AppConfiguration {
    static let activationPolicy: NSApplication.ActivationPolicy = .accessory
}

/// Pure app assembly (no business logic): builds ONE `SessionController` over the given clock and
/// wires it into both the `MenuBarController` title and the popover's `PopoverView`, so the status
/// item and the popover always reflect the same single state (spec §5 / §7 full-loop KPI).
enum AppComposition {
    @MainActor
    static func makeMenuBar(clock: any Clock, statusBar: NSStatusBar = .system) -> (SessionController, MenuBarController) {
        let controller = SessionController(clock: clock)
        let menuBar = MenuBarController(controller: controller, statusBar: statusBar)
        menuBar.setPopoverContent(PopoverView(controller: controller))
        return (controller, menuBar)
    }
}

/// Composition root and app lifecycle owner. Holds the single `SessionController` +
/// `MenuBarController` for the app's lifetime; the popover hosts `PopoverView` bound to that same
/// controller, closing the focus → overtime → break → next loop end-to-end.
@main
final class AppDelegate: NSObject, NSApplicationDelegate {

    private var controller: SessionController?
    private var menuBar: MenuBarController?

    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(AppConfiguration.activationPolicy)
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let (controller, menuBar) = AppComposition.makeMenuBar(clock: SystemClock())
        self.controller = controller
        self.menuBar = menuBar
    }
}
