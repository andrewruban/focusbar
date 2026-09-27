import Observation

/// Counts popover opens, bumped by `MenuBarController.onWillShowPopover`'s hook just before each one
/// (review round 19, R19-S1). `NSPopover` keeps its hosted SwiftUI content alive across opens, so a
/// view's own `.task` runs once, on the first; a view that must re-read something on every open
/// keys a `.task(id:)` on `count` instead. `FocusPickerView` does, to reload the recent-task names —
/// before this it kept offering a name removed in Settings (AC-05) until it was next rebuilt.
@MainActor
@Observable
final class PopoverOpenSignal {
    private(set) var count = 0

    func bump() {
        count += 1
    }
}
