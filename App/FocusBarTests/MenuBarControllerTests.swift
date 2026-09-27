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

    /// AC-01: the menu-bar title's format is unchanged, "and it never carries the intent text"
    /// (review round 19, R19-S4). Every other test here starts with `title: nil`, so appending the
    /// displayed intent to the title passed the full bundle.
    @Test("the status-item title never carries the focus intent — its format is the untitled one (AC-01, R19-S4)")
    func titleNeverCarriesTheIntent() {
        let controller = SessionController(clock: TestClock())
        let menu = MenuBarController(controller: controller)

        controller.start(focusDuration: .seconds(1500), title: "client x")
        menu.syncTitle()
        #expect(controller.displayedIntent == "client x", "sanity: the focus carries an intent the title could leak")

        let shown = menu.statusItem.button?.attributedTitle.string ?? ""
        #expect(!shown.contains("client x"), "the menu-bar title must never carry the intent — shows '\(shown)'")
        #expect(shown == TitleFormatter.attributedTitle(for: controller.state).string, "the format must be the one the state alone produces")
        #expect(menu.statusItem.button?.accessibilityValue() as? String == TitleFormatter.timeText(for: controller.state))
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
