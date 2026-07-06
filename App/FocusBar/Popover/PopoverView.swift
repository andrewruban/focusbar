import SwiftUI
import FocusCore

/// The popover root (T8): observes the single `SessionController` and switches on its state —
/// embedding the `FocusPickerView` when idle (to start a focus, AC-01) and the state-valid
/// `ControlsView` otherwise (to drive the loop, AC-04/AC-07). Bound to the live controller in T9.
struct PopoverView: View {

    let controller: SessionController

    var body: some View {
        VStack(spacing: 0) {
            if case .idle = controller.state {
                FocusPickerView { duration, title in
                    controller.start(focusDuration: duration, title: title)
                }
            } else {
                ControlsView(controller: controller)
            }
        }
        .frame(minWidth: 260)
    }
}
