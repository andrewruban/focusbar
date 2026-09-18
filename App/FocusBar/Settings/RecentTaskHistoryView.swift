import SwiftUI

/// The recent-task history list, with a per-row removal control (T11, AC-05). Reuses
/// `.borderless` buttons matching the rest of the settings form — no new component.
struct RecentTaskHistoryView: View {
    let model: NotificationSoundSettingsModel

    static let heading = "Recent tasks"
    static let removeButtonTitle = "×"

    /// Per-row tooltip for the removal button, for the Engineer's benefit: "×" alone is a cryptic
    /// glyph, and three stacked in a list give no indication which row each belongs to without
    /// lining them up by eye. The tooltip names the entry the button will actually remove.
    ///
    /// Note for anyone writing a test against this: the tooltip is NOT reachable from a hosted view
    /// tree — `.help` does not bridge to `NSView.toolTip` here, any more than the label or an
    /// accessibility identifier does. See `ViewTreeSearch.swift`, which records the measurement
    /// (review round 4, R4-F8). This exists for the UI, not as a test seam.
    static func removeButtonTooltip(for name: String) -> String {
        "Remove “\(name)” from recent tasks"
    }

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
                        .help(Self.removeButtonTooltip(for: name))
                    }
                }
            }
        }
    }
}
