import Testing
import Foundation
import FocusCore
@testable import FocusBar

/// T11 — global-hotkeys AC-06 / AC-15: while a shortcut is on and available, the popover controls
/// it stands for name its combination in their help text and accessibility hint; otherwise none do.
@MainActor
@Suite("Popover shortcut hints (AC-06)")
struct PopoverShortcutHintTests {

    private func hints(active: Set<GlobalShortcut>, labels: [GlobalShortcut: String] = [.startPause: "⌃⌥⌘P", .finish: "⌃⌥⌘F"]) -> ShortcutHints {
        ShortcutHints(isActive: { active.contains($0) }, combination: { labels[$0]! })
    }

    @Test("start/pause controls name ⌃⌥⌘P; End Early and Finish name ⌃⌥⌘F, pressed twice", arguments: [
        (SessionAction.pause, "Global shortcut: ⌃⌥⌘P"),
        (.resume, "Global shortcut: ⌃⌥⌘P"),
        (.startNext, "Global shortcut: ⌃⌥⌘P"),
        (.start, "Global shortcut: ⌃⌥⌘P"),
        (.endEarly, "Global shortcut: ⌃⌥⌘F, pressed twice"),
        (.finishOvertime, "Global shortcut: ⌃⌥⌘F, pressed twice"),
    ])
    func hintPerControl(action: SessionAction, expected: String) {
        #expect(hints(active: Set(GlobalShortcut.allCases)).hint(for: action) == expected)
    }

    @Test("Stop and Convert to Break are behind no shortcut")
    func noShortcutControls() {
        let all = hints(active: Set(GlobalShortcut.allCases))
        #expect(all.hint(for: .stop) == nil)
        #expect(all.hint(for: .convertToBreak) == nil)
    }

    @Test("a shortcut that is off or unavailable names nothing; the other still does")
    func inactiveShortcutNamesNothing() {
        let onlyFinish = hints(active: [.finish])
        #expect(onlyFinish.hint(for: .pause) == nil)
        #expect(onlyFinish.hint(for: .endEarly) != nil)
        #expect(hints(active: []).hint(for: .endEarly) == nil)
    }

    @Test("the label follows the Latin layout")
    func followsTheLayout() {
        let dvorak = hints(active: [.startPause], labels: [.startPause: "⌃⌥⌘L", .finish: "⌃⌥⌘U"])
        #expect(dvorak.hint(for: .pause) == "Global shortcut: ⌃⌥⌘L")
    }

    @Test("built from the live controller: hints appear only while the switch is on and the claim granted")
    func fromTheController() async {
        let rig = await GlobalShortcutControllerTests.Rig()
        let live = ShortcutHints(shortcuts: rig.sut, labels: ShortcutLabels(provider: FixedKeyLabelProvider()))
        #expect(live.hint(for: .pause) == nil, "off: nothing")
        rig.registrar.outcomes[.finish] = .clashesWithSystemShortcut
        rig.sut.setEnabled(true)
        #expect(live.hint(for: .pause) == "Global shortcut: ⌃⌥⌘P")
        #expect(live.hint(for: .endEarly) == nil, "unavailable: nothing")
    }

    @Test("the popover's controls and the stored-length Start take their hint from the same source")
    func viewsUseTheHints() {
        let source = hints(active: Set(GlobalShortcut.allCases))
        #expect(ControlsView.hint(for: .pause, from: source) == source.hint(for: .pause))
        #expect(ControlsView.hint(for: .pause, from: nil) == nil)
        #expect(FocusPickerView.storedLengthStartHint(from: source) == source.hint(for: .start))
        #expect(FocusPickerView.storedLengthStartHint(from: nil) == nil)
    }
}
