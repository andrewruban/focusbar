import SwiftUI
import FocusCore

/// The popover root (T8): observes the single `SessionController` and switches on its state —
/// embedding the `FocusPickerView` when idle (to start a focus, AC-01) and the state-valid
/// `ControlsView` otherwise (to drive the loop, AC-04/AC-07). Bound to the live controller in T9.
/// session-persistence (T12): when a `persistence` coordinator is supplied, renders its
/// `pendingNotice` if set — refreshed by `MenuBarController.onWillShowPopover` just before each
/// popover open, per spec AC-01/05/05b/10's "the next popover open".
struct PopoverView: View {

    let controller: SessionController
    var persistence: SessionPersistenceCoordinator?

    var body: some View {
        VStack(spacing: 0) {
            if let persistence, let notice = persistence.pendingNotice {
                NoticeBannerView(notice: notice) {
                    Task { await persistence.dismissNotice() }
                }
            }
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
