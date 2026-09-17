import SwiftUI

/// The "Notifications & Sound" section's mute toggle + declined-permission notice (T12,
/// AC-10/AC-11). Reuses the settings form's `Toggle`/caption-text convention — no new component.
struct NotificationSoundSectionView: View {
    let model: NotificationSoundSettingsModel

    static let heading = "Notifications & Sound"
    static let muteToggleLabel = "Mute completion sound"

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(Self.heading)
                .font(.subheadline)

            Toggle(Self.muteToggleLabel, isOn: muteBinding)

            if model.isNotificationPermissionDeclined {
                Text(NotificationSoundSettingsModel.declinedPermissionGuidance)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var muteBinding: Binding<Bool> {
        Binding(
            get: { model.soundMuted },
            set: { newValue in Task { await model.setSoundMuted(newValue) } }
        )
    }
}
