import Observation

/// Counts popover opens, bumped by `MenuBarController.onWillShowPopover`'s hook just before each one
/// (review round 19, R19-S1). `NSPopover` keeps its hosted SwiftUI content alive across opens, and
/// `MenuBarController.onWillShowPopover`'s doc says a view's own `.task` is not a reliable "about to
/// open" signal after the first open; a view that must re-read something on every open keys a
/// `.task(id:)` on `count` instead. `FocusPickerView` does, to reload the recent-task names, and
/// shows only names loaded for the current count (round 20, R20-S1). Why that was needed — a name
/// removed in Settings (AC-05) staying suggested — is reasoned from that doc and shown in a test
/// window that is never closed, not reproduced in the running app (labelled, review round 20,
/// R20-Q3).
@MainActor
@Observable
final class PopoverOpenSignal {
    private(set) var count = 0

    func bump() {
        count += 1
    }
}
