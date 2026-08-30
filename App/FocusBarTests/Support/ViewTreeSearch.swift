import AppKit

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
/// bridging too — `SettingsViewTests.swift` routinely finds five). The caller must assert the
/// expected count and pick the right one by position in the render-order tree, never by label.
@MainActor
func findAllButtons(in root: NSView) -> [NSButton] {
    var result: [NSButton] = []
    if let button = root as? NSButton { result.append(button) }
    for subview in root.subviews { result.append(contentsOf: findAllButtons(in: subview)) }
    return result
}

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
