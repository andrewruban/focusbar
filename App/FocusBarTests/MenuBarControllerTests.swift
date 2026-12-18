import Testing
import Foundation
import AppKit
import SwiftUI
import Observation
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
    /// (review round 19, R19-S4). Every other test here starts with `title: nil`, so a title that
    /// carried the intent was reasoned to pass every other test (corrected, review round 20,
    /// R20-Q1: this said "passed the full bundle"; the one recorded run, TITLE-appendIntent, also
    /// broke `RestoreLatencyTests`, whose exact-string check its appended space changes).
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

    // MARK: The status item's menu (fix 2026-12-18-no-way-to-quit, the owner's follow-up)

    /// A controller whose popover has content, on a status bar of its own. The content matters:
    /// `NSPopover.show` with no content view controller raises, and an Objective-C exception
    /// under a Swift test leaves the test never finishing (seen while writing these tests).
    private func controllerWithPopover() -> MenuBarController {
        let controller = SessionController(clock: TestClock())
        let menu = MenuBarController(controller: controller, statusBar: NSStatusBar())
        menu.setPopoverContent(PopoverView(controller: controller))
        return menu
    }

    private func mouseEvent(_ type: NSEvent.EventType, flags: NSEvent.ModifierFlags = []) throws -> NSEvent {
        try #require(NSEvent.mouseEvent(
            with: type, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
            context: nil, eventNumber: 0, clickCount: 1, pressure: 0))
    }

    @Test("a right click and a control-click ask for the menu; a plain left click and no event do not")
    func secondaryClickDetection() throws {
        #expect(MenuBarController.isSecondaryClick(try mouseEvent(.rightMouseUp)))
        #expect(MenuBarController.isSecondaryClick(try mouseEvent(.leftMouseUp, flags: .control)))
        #expect(!MenuBarController.isSecondaryClick(try mouseEvent(.leftMouseUp)))
        #expect(!MenuBarController.isSecondaryClick(try mouseEvent(.leftMouseUp, flags: .command)))
        #expect(!MenuBarController.isSecondaryClick(nil), "a programmatic click has no event and opens the popover")
    }

    @Test("the status-item button sends its action for a right mouse-up as well as a left one")
    func buttonSendsActionOnBothMouseUps() throws {
        let menu = MenuBarController(controller: SessionController(clock: TestClock()))
        let button = try #require(menu.statusItem.button)

        // `sendAction(on:)` is the only reader of the mask: it returns the one it replaces.
        let mask = NSEvent.EventTypeMask(rawValue: UInt64(button.sendAction(on: [.leftMouseUp])))

        #expect(mask.contains(.rightMouseUp), "without it AppKit never tells the controller about a right click")
        #expect(mask.contains(.leftMouseUp))
    }

    @Test("a secondary click presents the menu and does not open the popover; a primary click does the opposite")
    func clickRouting() {
        let menu = controllerWithPopover()
        var presented: [NSMenu] = []
        var willShow = 0
        menu.presentContextMenu = { presented.append($0) }
        menu.onWillShowPopover = { willShow += 1 }

        menu.handleClick(isSecondary: true)
        #expect(presented.count == 1)
        #expect(willShow == 0, "a secondary click must not open the popover")
        #expect(presented.first?.items.last?.title == PopoverView.quitButtonTitle)

        menu.handleClick(isSecondary: false)
        #expect(willShow == 1, "a primary click still opens the popover")
        #expect(presented.count == 1, "a primary click must not present the menu")
    }

    @Test("before settings are wired the menu is Open, a separator and Quit; each item does its own job when chosen")
    func contextMenuWithoutSettings() throws {
        let menu = controllerWithPopover()
        var quits = 0
        var willShow = 0
        menu.quitApp = { quits += 1 }
        menu.onWillShowPopover = { willShow += 1 }

        let items = menu.makeContextMenu().items
        #expect(items.map(\.title) == [MenuBarController.openMenuItemTitle, "", PopoverView.quitButtonTitle])
        try #require(items.count == 3)
        #expect(items[1].isSeparatorItem)

        // Chosen the way AppKit chooses a menu item: its own action sent to its own target.
        func choose(_ item: NSMenuItem) throws {
            let target = try #require(item.target as? NSObject, "\(item.title) has no target")
            _ = target.perform(try #require(item.action), with: item)
        }
        try choose(items[2])
        #expect(quits == 1)
        #expect(willShow == 0, "quitting must not open the popover")

        try choose(items[0])
        #expect(willShow == 1, "Open must open the popover")
        #expect(quits == 1)
    }

    @Test("with settings wired the menu gains Settings… between Open and Quit, and choosing it opens settings only")
    func contextMenuWithSettings() throws {
        let menu = controllerWithPopover()
        var opened = 0
        var quits = 0
        menu.openSettings = { opened += 1 }
        menu.quitApp = { quits += 1 }

        let items = menu.makeContextMenu().items
        #expect(items.map(\.title) == [
            MenuBarController.openMenuItemTitle, MenuBarController.settingsMenuItemTitle, "", PopoverView.quitButtonTitle,
        ])
        try #require(items.count == 4)

        let target = try #require(items[1].target as? NSObject)
        _ = target.perform(try #require(items[1].action), with: items[1])
        #expect(opened == 1)
        #expect(quits == 0)
    }

    // MARK: The popover opens at its content's current size (fix 2026-12-18-popover-opens-below-menu-bar)

    @Observable @MainActor
    final class ResizableContentModel { var height: CGFloat = 300 }

    struct ResizableContent: View {
        let model: ResizableContentModel
        var body: some View { Color.clear.frame(width: 260, height: model.height) }
    }

    /// In the real app the popover opened well below the menu bar whenever its content had become
    /// shorter while it was closed — the focus form giving way to a running focus's three
    /// controls. `NSPopover` placed itself for the size it last had, then shrank to the content
    /// and kept its bottom edge, so its top dropped by the difference (measured outside the app:
    /// 190 pt for a 190 pt shrink; none once the size is set before the show).
    ///
    /// A shown popover's frame cannot be read here — `show` never reaches `isShown` in this host —
    /// so this pins the cause: after a primary click the popover's size is its content's current
    /// fitting size, including when the content changed in the same turn as the click.
    @Test("a primary click sizes the popover to its content's current size before showing it")
    func clickSizesThePopoverToItsContent() throws {
        let model = ResizableContentModel()
        let menu = MenuBarController(controller: SessionController(clock: TestClock()), statusBar: NSStatusBar())
        menu.setPopoverContent(ResizableContent(model: model))

        menu.handleClick(isSecondary: false)
        #expect(abs(menu.popoverContentSize.height - 300) < 0.5, "opened at \(menu.popoverContentSize.height) pt for 300 pt of content")

        // Shorter, and changed in the same turn as the next click — as a pre-open hook would.
        model.height = 110
        menu.handleClick(isSecondary: false)
        #expect(abs(menu.popoverContentSize.height - 110) < 0.5, "opened at \(menu.popoverContentSize.height) pt for 110 pt of content")
        #expect(abs(menu.popoverContentSize.width - 260) < 0.5)
    }
}
