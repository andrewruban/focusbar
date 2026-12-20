import Testing
import Foundation
import AppKit
import SwiftUI
import FocusCore
@testable import FocusBar

/// A menu bar whose popover has content, as every production one has. A primary click on one with
/// none left the test host hung in `NSPopover.show`, so every test here that clicks builds this.
@MainActor
func clickableMenuBar() -> MenuBarController {
    let menu = MenuBarController(controller: SessionController(clock: TestClock()), statusBar: NSStatusBar())
    menu.setPopoverContent(Text("popover"))
    return menu
}

/// app-chrome-settings T6 — the menu-bar item drawn in the chosen format (AC-07), its announcement
/// (AC-08), the menu-bar click marking itself (ADR-0006), and the launch presentation (AC-06b).
@MainActor
@Suite struct MenuBarAppChromeTests {

    /// Drives a controller through every `TimerState` case, calling `visit` in each.
    static func walkEveryState(_ visit: (SessionController) -> Void) {
        let clock = TestClock()
        let c = SessionController(clock: clock)
        visit(c)                                               // idle
        c.start(focusDuration: .seconds(60), title: nil)
        visit(c)                                               // focus
        c.pause()
        visit(c)                                               // paused
        c.resume()
        clock.advance(by: .seconds(65)); _ = c.tick()
        visit(c)                                               // overtime
        _ = c.convertToBreak()
        visit(c)                                               // break
        c.cancel()
        c.start(focusDuration: .seconds(1), title: nil)
        clock.advance(by: .seconds(2)); _ = c.tick()
        _ = c.finishOvertime()
        visit(c)                                               // awaiting next
    }

    @Test("the item is drawn in the format it is given, and a change re-draws at once, in every state (AC-07)")
    func formatChangeRedrawsInEveryState() {
        var visited: Set<String> = []
        Self.walkEveryState { controller in
            visited.insert(String(describing: controller.state).components(separatedBy: "(").first!)
            let menu = MenuBarController(controller: controller, statusBar: NSStatusBar(), titleFormat: .timeOnly)
            #expect(menu.statusItem.button?.attributedTitle.string
                    == TitleFormatter.attributedTitle(for: controller.state, format: .timeOnly).string)
            for format in MenuBarTitleFormat.allCases {
                menu.titleFormat = format
                // No run-loop turn, no tick: the re-draw is part of setting the format.
                #expect(menu.statusItem.button?.attributedTitle.string
                        == TitleFormatter.attributedTitle(for: controller.state, format: format).string,
                        "\(controller.state) in \(format)")
            }
        }
        #expect(visited.count == 6, "every TimerState case visited: \(visited)")
    }

    @Test("the format survives a state change: the next tick draws in it too")
    func formatAppliesToLaterStates() {
        let controller = SessionController(clock: TestClock())
        let menu = MenuBarController(controller: controller, statusBar: NSStatusBar(), titleFormat: .iconOnly)
        controller.start(focusDuration: .seconds(1500), title: nil)
        menu.syncTitle()
        #expect(menu.statusItem.button?.attributedTitle.string.contains("25:00") == false)
    }

    @Test("the announced label and value are the same in every format, and name the phase (AC-08)")
    func announcementIdenticalAcrossFormats() {
        Self.walkEveryState { controller in
            let menu = MenuBarController(controller: controller, statusBar: NSStatusBar())
            var values: Set<String> = []
            var labels: Set<String> = []
            for format in MenuBarTitleFormat.allCases {
                menu.titleFormat = format
                values.insert(menu.statusItem.button?.accessibilityValue() as? String ?? "<none>")
                labels.insert(menu.statusItem.button?.accessibilityLabel() ?? "<none>")
            }
            #expect(values == [TitleFormatter.accessibilityValue(for: controller.state)], "\(controller.state)")
            #expect(labels == ["FocusBar timer"])
        }
    }

    @Test("a click on the item marks itself before the popover shows, and the mark is consumed once")
    func clickMarksItself() {
        let menu = clickableMenuBar()
        var uptime: TimeInterval = 100
        menu.now = { uptime }
        var markedWhenShowing: Bool?
        menu.onWillShowPopover = { markedWhenShowing = menu.hasOwnClickMark }

        #expect(!menu.consumeOwnClickMark(), "no click yet")
        menu.handleClick(isSecondary: false)
        #expect(markedWhenShowing == true, "the mark must exist before the popover shows")
        #expect(menu.consumeOwnClickMark())
        #expect(!menu.consumeOwnClickMark(), "a mark answers one activation only")

        // A mark left by a click that activated nothing does not outlive its window. The menu is
        // not put on screen: a real menu runs AppKit's tracking loop until dismissed, which the
        // test host never does.
        menu.presentContextMenu = { _ in }
        menu.handleClick(isSecondary: true)
        #expect(menu.hasRecentOwnClickMark, "a fresh mark is recent, and reading it does not spend it")
        #expect(menu.hasRecentOwnClickMark)
        uptime += MenuBarController.ownClickActivationWindow + 0.1
        #expect(!menu.hasRecentOwnClickMark, "an expired mark is not recent (round 2, R2-4)")
        #expect(!menu.consumeOwnClickMark())
    }

    @Test("the launch presentation is the stored Dock choice, and the agent default in the test host (AC-06b)")
    func launchPresentation() {
        #expect(AppComposition.launchPresentation(storedShowsDockIcon: true, isRunningUnitTests: false) == .regular)
        #expect(AppComposition.launchPresentation(storedShowsDockIcon: false, isRunningUnitTests: false) == .agent)
        #expect(AppComposition.launchPresentation(storedShowsDockIcon: true, isRunningUnitTests: true) == .agent)
    }
}

/// app-chrome-settings T6 — what an activation does in the running app: the rule of T5 fed with the
/// app's real facts, and the settings window shown when it says so (AC-06, AC-17).
@MainActor
@Suite struct ActivationHandlingTests {

    @Test("a reopen shows the settings window once launch has finished, and does nothing before")
    func reopenShowsSettings() {
        let menu = MenuBarController(controller: SessionController(clock: TestClock()), statusBar: NSStatusBar())
        var shown = 0
        let beforeLaunch = AppComposition.handleActivation(.reopen, presentation: .agent, menuBar: menu,
                                                           hasVisibleWindow: false, isLaunchActivation: false, showSettings: nil, bringWelcomeForward: nil)
        #expect(!beforeLaunch)
        let afterLaunch = AppComposition.handleActivation(.reopen, presentation: .agent, menuBar: menu,
                                                          hasVisibleWindow: true, isLaunchActivation: false, showSettings: { shown += 1 }, bringWelcomeForward: nil)
        #expect(afterLaunch)
        #expect(shown == 1)
    }

    @Test("becoming active by a menu-bar click opens nothing; the next switch-in does")
    func menuBarClickThenSwitchIn() {
        let menu = clickableMenuBar()
        var shown = 0
        menu.handleClick(isSecondary: false)
        let byClick = AppComposition.handleActivation(.becameActive, presentation: .regular, menuBar: menu,
                                                      hasVisibleWindow: false, isLaunchActivation: false, showSettings: { shown += 1 }, bringWelcomeForward: nil)
        #expect(!byClick)
        #expect(shown == 0)
        let switchIn = AppComposition.handleActivation(.becameActive, presentation: .regular, menuBar: menu,
                                                       hasVisibleWindow: false, isLaunchActivation: false, showSettings: { shown += 1 }, bringWelcomeForward: nil)
        #expect(switchIn)
        #expect(shown == 1)
    }

    @Test("a reopen does not spend the click mark a following activation needs")
    func reopenLeavesTheMark() {
        let menu = clickableMenuBar()
        menu.handleClick(isSecondary: false)
        _ = AppComposition.handleActivation(.reopen, presentation: .regular, menuBar: menu,
                                            hasVisibleWindow: false, isLaunchActivation: false, showSettings: {}, bringWelcomeForward: nil)
        #expect(menu.hasOwnClickMark)
    }

    @Test("the presentation the handler reads is the app's actual activation policy")
    func presentationFromPolicy() {
        #expect(AppPresentation(activationPolicy: .regular) == .regular)
        #expect(AppPresentation(activationPolicy: .accessory) == .agent)
        #expect(AppPresentation(activationPolicy: .prohibited) == .agent)
    }
}
