import Testing
import Foundation
import AppKit
import SwiftUI
import FocusCore
@testable import FocusBar

/// T6 — the AppKit plumbing (ADR-0003): an NSStatusItem showing the formatter's attributed title
/// bound to the observed controller (AC-05), and an NSPopover hosting SwiftUI via NSHostingController.
@MainActor
@Suite struct MenuBarControllerTests {

    @Test("status-item title shows the formatter's attributed string and tracks state changes (AC-05)")
    func titleReflectsState() {
        let controller = SessionController(clock: TestClock())
        let menu = MenuBarController(controller: controller)

        #expect(menu.statusItem.button?.attributedTitle.string.contains("Ready") == true)

        controller.start(focusDuration: .seconds(1500), title: nil)
        menu.syncTitle()

        #expect(menu.statusItem.button?.attributedTitle.string.contains("25:00") == true)
    }

    @Test("the status-item button wires a toggle action")
    func buttonWiresToggle() {
        let controller = SessionController(clock: TestClock())
        let menu = MenuBarController(controller: controller)
        #expect(menu.statusItem.button?.action != nil)
    }

    @Test("popover content is a SwiftUI view hosted via NSHostingController")
    func popoverHostsSwiftUI() {
        let controller = SessionController(clock: TestClock())
        let menu = MenuBarController(controller: controller)
        menu.setPopoverContent(PopoverView(controller: controller))
        #expect(menu.isPopoverHosted)
    }
}
