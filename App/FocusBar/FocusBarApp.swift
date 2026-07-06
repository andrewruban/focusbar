import AppKit
import FocusCore

/// App-wide launch configuration. The MVP is a **menu-bar-only agent** (spec §8): `.accessory`
/// activation policy + `LSUIElement` in `Info.plist` ⇒ a status-item presence with no Dock icon
/// and no default main window. Kept as a named constant so the scaffold smoke test can assert the
/// agent posture without launching the app.
enum AppConfiguration {
    static let activationPolicy: NSApplication.ActivationPolicy = .accessory
}

/// Composition root and app lifecycle owner. For the T1 scaffold it stands up a **bare** status
/// item so the agent is visibly running; T6/T9 replace this with the real `MenuBarController` +
/// `SessionController` wiring. Nothing here is business logic — it is pure app assembly.
@main
final class AppDelegate: NSObject, NSApplicationDelegate {

    private var statusItem: NSStatusItem?

    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(AppConfiguration.activationPolicy)
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.title = "FocusBar"
        statusItem = item
    }
}
