import SwiftUI

/// The "Worklog" settings section: one toggle (today-worklog T13, spec US-04). Reuses the settings
/// form's `Toggle` and subheadline convention from `NotificationSoundSectionView` — no new
/// component.
struct WorklogSectionView: View {
    let model: WorklogSettingsModel

    static let heading = "Worklog"
    static let overtimeToggleLabel = "Count overtime as focus time"

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(Self.heading)
                .font(.subheadline)
            Toggle(Self.overtimeToggleLabel, isOn: overtimeBinding)
                .disabled(isToggleDisabled)
        }
    }

    /// The toggle is unavailable until the stored value has been read (`WorklogSettingsModel.isKnown`).
    /// A property so a test can read what `body` passes to `.disabled`: the hosted checkbox is not
    /// reachable from a test on this host.
    var isToggleDisabled: Bool { !model.isKnown }

    /// Not `private`, so a test can drive the binding the toggle is given: on this host a hosted
    /// checkbox `Toggle` is not an `NSButton` (see `HostedToggleBridging`), so the control itself
    /// cannot be clicked from a test.
    var overtimeBinding: Binding<Bool> {
        Binding(
            get: { model.overtimeCountsAsFocus },
            set: { newValue in Task { await model.setOvertimeCountsAsFocus(newValue) } }
        )
    }
}
