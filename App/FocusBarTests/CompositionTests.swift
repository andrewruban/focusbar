import Testing
import Foundation
import AppKit
import FocusCore
@testable import FocusBar

/// T9 — the composition root wires ONE SessionController into both the menu-bar title and the
/// popover, so a session driven from the popover is truthfully reflected in the title (AC-01/AC-07,
/// §7 full-loop KPI). The end-to-end manual loop is the ship gate; here we assert the wiring.
@MainActor
@Suite struct CompositionTests {

    @Test("composition hosts the popover and drives the title from the same single controller")
    func wiresOneControllerIntoMenuAndPopover() {
        let (controller, menuBar) = AppComposition.makeMenuBar(clock: TestClock())

        #expect(menuBar.isPopoverHosted)
        #expect(menuBar.statusItem.button?.attributedTitle.string.contains("Ready") == true)

        controller.start(focusDuration: .seconds(1500), title: nil)
        menuBar.syncTitle()

        #expect(menuBar.statusItem.button?.attributedTitle.string.contains("25:00") == true)
    }
}
