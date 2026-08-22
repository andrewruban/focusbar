import SwiftUI
import FocusCore

/// Renders one queued pending notice (ADR-0005) with a dismiss action. Reuses the popover's
/// existing SwiftUI style (`ControlsView`'s bordered-button convention) — no new component
/// library or design language introduced (architecture-map.md §Frontend).
struct NoticeBannerView: View {
    let notice: PendingNotice
    let onDismiss: () -> Void

    var body: some View {
        HStack {
            Text(Self.text(for: notice))
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button("Dismiss", action: onDismiss)
                .buttonStyle(.borderless)
        }
        .padding(10)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
        .padding([.horizontal, .top], 12)
    }

    /// The copy for each notice kind (spec AC-01/05/05b/10) — a pure function, unit-tested
    /// directly, mirroring `TitleFormatter`'s state-to-text convention.
    static func text(for notice: PendingNotice) -> String {
        switch notice {
        case .restoreBanner:
            return "Resumed your focus session."
        case .unrestorableState:
            return "Your previous session couldn't be restored and was reset."
        case .damagedHistory:
            return "Some records in your history couldn't be read."
        case .writeFailure:
            return "This session currently can't be saved."
        case .settingsWriteFailure:
            return "Your rhythm couldn't be saved."
        case .corruptedSettings:
            // Deliberately doesn't say "part of" (review round 2, G9): this copy covers both a
            // single invalid field falling back and a launch read that threw and reset everything —
            // "part of" was untrue of the second case, where nothing was actually read.
            return "Your saved rhythm couldn't be used, so it was reset to the Deep Work default."
        case .historyUnavailable:
            return "Your history couldn't be opened and hasn't been discarded."
        }
    }
}
