import AppKit
import SwiftUI
@testable import FocusBar

/// Recursively locates a real, AppKit-rendered control inside a hosted SwiftUI view tree — used to
/// drive an actual button/menu-item click rather than invoking a composed closure a level above the
/// control that would actually receive it (review round 5, NEW-1a: three of the seven untested
/// seams need exactly this to prove the RENDERED control is wired, not just the model underneath).
/// SwiftUI's AppKit-backed `Button` (`SwiftUIAppKitButton`, a private `NSButton` subclass) renders
/// its label as a nested SwiftUI text layer rather than setting AppKit's own `title` property —
/// `.title` (and, headlessly, the accessibility label — AX properties are not computed outside a
/// real window-server connection) both come back empty, so this cannot match by visible text. It
/// collects every `NSButton` instance instead — callers across multiple suites use this, not one
/// (corrected, review round 17, stage-2: the prior "exactly one in each of this suite's hosted
/// contents" claim is false and has been since round 14's `.borderless` preset buttons started
/// bridging too — `SettingsViewTests.swift` finds the three preset buttons, plus the two toggle
/// checkboxes on a host where a checkbox `Toggle` is an `NSButton`; see `HostedToggleBridging`
/// below for the hosts where it is not). The caller must assert the expected count and pick the
/// right one by position in the render-order tree, never by label.
@MainActor
func findAllButtons(in root: NSView) -> [NSButton] {
    var result: [NSButton] = []
    if let button = root as? NSButton { result.append(button) }
    for subview in root.subviews { result.append(contentsOf: findAllButtons(in: subview)) }
    return result
}

/// Whether THIS host's SwiftUI renders a checkbox `Toggle` as a real `NSButton` — measured, not
/// assumed from an OS version number.
///
/// It did on every host this suite ran on through `v0.4.0`. On macOS 27.2.1 (Xcode 26.6) it does
/// not: a hosted `Toggle`, default or `.toggleStyle(.checkbox)`, leaves only a `KeyViewProxy` and a
/// `_FocusRingView` in the AppKit tree — no `NSControl`, and so no `state` to read. A `.borderless`
/// `Button` still bridges to `SwiftUIAppKitButton` there, and `.toggleStyle(.switch)` to an
/// `NSSwitch`. The accessibility tree is no way around it: `accessibilityChildren()` on the hosting
/// view is empty in the test host, as `findAllButtons`' own doc already says of AX properties.
///
/// So a count that includes the toggles is right on one kind of host and wrong on the other. Four
/// tests failed on exactly that (`presetActionRealHostedButtonClickAdoptsThePreset`,
/// `toggleRealHostedCheckboxesReflectTheirOwnValues`, `hostedRemovalButtonRemovesExactlyThatEntry`,
/// `wiredSettingsWindowReadsTheRealEnrichmentStore`). They take the expected count from
/// `checkboxButtons(for:)` instead of a literal, so each still asserts an EXACT count on either
/// host, and a test that needs a checkbox's `state` is enabled only where there is one to read.
///
/// The probe fails loud, not quiet: if it ever disagreed with how the real settings window
/// renders, the exact-count `#require` in those tests goes red rather than passing.
@MainActor
enum HostedToggleBridging {
    static let checkboxToggleIsAnNSButton: Bool = {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 240, height: 80),
            styleMask: [.titled], backing: .buffered, defer: false
        )
        // A programmatically created window releases itself on `close()` by default, on top of
        // ARC's own release at the end of this scope.
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let host = NSHostingView(rootView: Toggle("probe", isOn: .constant(true)))
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        return findAllButtons(in: host).count == 1
    }()

    /// How many `NSButton`s `findAllButtons` returns for `toggleCount` checkbox `Toggle`s on this
    /// host: all of them where a checkbox bridges, none where it does not.
    static func checkboxButtons(for toggleCount: Int) -> Int {
        checkboxToggleIsAnNSButton ? toggleCount : 0
    }

    /// How many `NSButton`s the settings window's "App" section adds on this host, in the state its
    /// model is in now — measured by hosting the section alone, for the reason this type exists:
    /// its two checkbox toggles bridge only on some hosts, and whether its picker does is not
    /// assumed either. A wired-window count that left the section out was satisfied on the
    /// development host by the section's own "Reset local data…" button standing in for the
    /// seeded task's removal button before the history had loaded (app-chrome-settings T12).
    static func appChromeSectionButtons(_ section: AppChromeSection) -> Int {
        hostedButtons(AppChromeSectionView(section: section))
    }

    /// The same for the "Global shortcuts" section (global-hotkeys T10): its one switch is a
    /// checkbox `Toggle`, so it bridges only where `checkboxToggleIsAnNSButton` holds. The wired
    /// window's count left it out and went red on CI's runner, which bridges it (13, expected 12 —
    /// run 50607829599, 2026-12-20), while the development host, which does not, stayed green.
    static func globalShortcutsSectionButtons(_ model: GlobalShortcutsSettingsModel) -> Int {
        hostedButtons(GlobalShortcutsSectionView(model: model))
    }

    private static func hostedButtons(_ view: some View) -> Int {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: SettingsWindowController.contentWidth, height: 300),
            styleMask: [.titled], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let host = NSHostingView(rootView: view)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        return findAllButtons(in: host).count
    }
}

/// There is deliberately NO `findButton(identifier:)` / `findButton(tooltip:)` here, and adding one
/// will not work — this is recorded so the next person does not spend the afternoon round 4 spent
/// (R4-F8).
///
/// Round 4's reviewers proposed selecting a per-row button by `accessibilityIdentifier` instead of
/// by position. It was implemented and **measured**: a hosted `RecentTaskHistoryView` with
/// `.accessibilityIdentifier` set on each row's button yields three `SwiftUIAppKitButton` instances
/// whose `accessibilityIdentifier()`, `toolTip` AND `title` are ALL empty. `.help(_:)` was then
/// tried on the theory that it maps to plain stored `NSView.toolTip` — same result, `nil`. Dumping
/// the whole hosted tree found no AppKit-visible state distinguishing the three buttons from one
/// another at all.
///
/// So positional selection is not laziness here, it is the only thing available headlessly. The
/// defect it risks — rows and buttons disagreeing about order — must therefore be pinned by
/// exercising EVERY row and asserting each removes its own name, which is what
/// `hostedRemovalButtonRemovesExactlyThatEntry` does. One row clicked positionally proves nothing;
/// all rows clicked positionally proves the correspondence.
///
/// The `NSTextField` sibling of `findAllButtons` above (review round 11, R11-4) — unlike a
/// SwiftUI `Button`'s label, a SwiftUI `TextField`'s placeholder DOES reach AppKit's own
/// `placeholderString` on the bridged `NSTextField`, so this is verifiable headlessly, in a real
/// hosted window, in a way `findAllButtons`'s label search is not.
@MainActor
func findAllTextFields(in root: NSView) -> [NSTextField] {
    var result: [NSTextField] = []
    if let field = root as? NSTextField { result.append(field) }
    for subview in root.subviews { result.append(contentsOf: findAllTextFields(in: subview)) }
    return result
}
