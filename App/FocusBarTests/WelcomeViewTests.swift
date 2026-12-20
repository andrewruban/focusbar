import Testing
import AppKit
import SwiftUI
import FocusCore
@testable import FocusBar

/// first-run-onboarding T6 (spec AC-01, AC-09, AC-11; §6 "Fits the smallest supported display",
/// "Keyboard and VoiceOver"): the welcome's one page. What only VoiceOver itself can show — how it
/// reads each control — is the manual check in `test-plan.md`; the test host computes no
/// accessibility tree (`findAllButtons`' doc).
@MainActor
@Suite("WelcomeView — one page, labelled controls (first-run-onboarding T6)", .serialized)
struct WelcomeViewTests {

    // MARK: Where FocusBar lives (AC-01, US-03)

    @Test("the page says FocusBar lives in the menu bar and names the three ways back")
    func whereItLives() {
        #expect(WelcomeView.whereText.contains("menu bar"))
        let ways = WelcomeView.ifHiddenText
        #expect(ways.contains("Dock"), "turn on the Dock icon")
        #expect(ways.contains("global shortcuts"), "use the global shortcuts")
        for place in ["Finder", "Launchpad", "Spotlight"] {
            #expect(ways.contains(place), "open FocusBar again from \(place)")
        }
    }

    // MARK: Presets (AC-01)

    @Test("each preset is listed with its focus and break lengths, in the settings window's order")
    func presetsWithLengths() {
        #expect(WelcomeView.presetOrder == RhythmPreset.allCases)
        #expect(WelcomeView.presetDetail(.classic) == "25 min focus, 5 min break")
        #expect(WelcomeView.presetDetail(.deepWork) == "50 min focus, 10 min break")
        #expect(WelcomeView.presetDetail(.sprint) == "15 min focus, 3 min break")
    }

    @Test("the session line has its own text, shown only while the model says so")
    func sessionLine() async {
        let rig = await WelcomeRig()
        let model = rig.openWelcome()
        #expect(!WelcomeView.nextSegmentText.isEmpty)
        #expect(!model.showsNextSegmentLine)
        rig.session.start(focusDuration: .seconds(1500), title: nil)
        #expect(model.showsNextSegmentLine)
    }

    // MARK: Shortcut rows (AC-11)

    @Test("both shortcuts are named as the settings window names them, an unavailable one with its reason")
    func shortcutRows() async {
        let rig = await WelcomeRig()
        rig.shortcutsRig.registrar.outcomes[.finish] = .refusedBySystem
        rig.shortcuts.apply()
        let model = rig.openWelcome()
        #expect(model.shortcutRows == rig.shortcuts.rows, "the same rows the settings section shows")
        #expect(model.shortcutRows.first { $0.shortcut == .finish }?.status == GlobalShortcutsSettingsModel.refusedText)
        #expect(model.shortcutRows.first { $0.shortcut == .startPause }?.status == nil)
    }

    @Test("with the welcome's switch turned off, no row claims a combination is unavailable")
    func rowsWithTheSwitchOff() async {
        let rig = await WelcomeRig()
        rig.shortcutsRig.registrar.outcomes[.finish] = .refusedBySystem
        rig.shortcuts.apply()
        let model = rig.openWelcome()
        model.choices.usesGlobalShortcuts = false
        #expect(model.shortcutRows.allSatisfy { $0.status == nil })
        #expect(model.shortcutRows.map(\.combination) == rig.shortcuts.rows.map(\.combination))
    }

    // MARK: Notifications row (AC-04)

    @Test("the notifications row has a text for each answer and a button only while not asked")
    func notificationTexts() {
        #expect(WelcomeView.notificationText(for: .allowed).contains("on"))
        #expect(WelcomeView.notificationText(for: .denied).contains("System Settings"),
                "off, and where to turn them on")
        #expect(!WelcomeView.allowNotificationsLabel.isEmpty)
    }

    @Test("approval needed is named as such on the open-at-login row")
    func approvalNeededText() async {
        let rig = await WelcomeRig(login: .approvalNeeded)
        let model = rig.openWelcome()
        #expect(WelcomeView.loginDetail(for: model) == AppChromeSectionView.approvalNeededText)
        let off = await WelcomeRig(login: .off)
        #expect(WelcomeView.loginDetail(for: off.openWelcome()) == nil)
    }

    // MARK: Labels and keys (AC-01, §6)

    @Test("every control carries its own label; Start and Skip are named")
    func labels() {
        let labels = WelcomeView.controlLabels
        #expect(labels.count == Set(labels).count, "no two controls share a label: \(labels)")
        #expect(labels.allSatisfy { !$0.isEmpty })
        for expected in [WelcomeView.startLabel, WelcomeView.skipLabel, WelcomeView.presetPickerLabel,
                         AppChromeSectionView.dockIconLabel, AppChromeSectionView.openAtLoginLabel,
                         GlobalShortcutsSettingsModel.switchLabel, WelcomeView.allowNotificationsLabel] {
            #expect(labels.contains(expected), "\(expected)")
        }
    }

    // Return and Escape are not asserted here: on this host a bordered SwiftUI `Button` does not
    // bridge to an `NSButton` at all (measured while writing this suite: `findAllButtons` found
    // none), so its key equivalent cannot be read. `WelcomeWindowControllerTests` asserts the
    // window's own handling of both keys instead, which is what the Engineer's key press reaches.

    // MARK: Size (§6)

    @Test("the whole page fits 1280 × 800 less the menu bar, whatever size it is offered")
    func fitsTheSmallestDisplay() async {
        let rig = await WelcomeRig(login: .approvalNeeded)
        let model = rig.openWelcome()
        rig.session.start(focusDuration: .seconds(1500), title: nil)     // the session line shown too
        await model.loadNotificationState()
        let hosting = NSHostingController(rootView: WelcomeWindowLayout.sized(AnyView(WelcomeView(model: model))))
        let smallest = hosting.sizeThatFits(in: .zero)
        let largest = hosting.sizeThatFits(in: NSSize(width: 10_000, height: 10_000))
        // The menu bar is 24 pt, 37 pt on a display with a camera housing; the window's title bar
        // takes 28 pt more.
        #expect(smallest.width <= 1280 && smallest.height <= 800 - 37 - 28, "\(smallest)")
        #expect(abs(smallest.width - WelcomeWindowLayout.contentWidth) < 0.5, "\(smallest)")
        #expect(abs(largest.width - smallest.width) < 0.5 && abs(largest.height - smallest.height) < 0.5,
                "the page's size must not depend on the size offered: \(smallest) against \(largest)")
    }
}
