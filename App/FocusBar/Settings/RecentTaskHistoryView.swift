import SwiftUI

/// The recent-task history list, with a per-row removal control (T11, AC-05). Reuses
/// `.borderless` buttons matching the rest of the settings form — no new component.
struct RecentTaskHistoryView: View {
    let model: NotificationSoundSettingsModel

    static let heading = "Recent tasks"
    static let removeButtonTitle = "×"

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(Self.heading)
                .font(.subheadline)
            if model.recentTaskNames.isEmpty {
                Text("No recent tasks yet.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(model.recentTaskNames, id: \.self) { name in
                    HStack {
                        Text(name)
                            .font(.caption)
                        Spacer()
                        Button(Self.removeButtonTitle) {
                            Task { await model.removeTaskName(name) }
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }
        }
    }
}
