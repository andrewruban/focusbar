import AppKit

/// Recursively locates a real, AppKit-rendered control inside a hosted SwiftUI view tree — used to
/// drive an actual button/menu-item click rather than invoking a composed closure a level above the
/// control that would actually receive it (review round 5, NEW-1a: three of the seven untested
/// seams need exactly this to prove the RENDERED control is wired, not just the model underneath).
/// SwiftUI's AppKit-backed `Button` (`SwiftUIAppKitButton`, a private `NSButton` subclass) renders
/// its label as a nested SwiftUI text layer rather than setting AppKit's own `title` property —
/// `.title` (and, headlessly, the accessibility label — AX properties are not computed outside a
/// real window-server connection) both come back empty, so this cannot match by visible text. It
/// collects every `NSButton` instance instead; the caller picks the right one by position in the
/// tree (there is exactly one in each of this suite's hosted contents) rather than by label.
@MainActor
func findAllButtons(in root: NSView) -> [NSButton] {
    var result: [NSButton] = []
    if let button = root as? NSButton { result.append(button) }
    for subview in root.subviews { result.append(contentsOf: findAllButtons(in: subview)) }
    return result
}
