import SwiftUI
import FocusCore

/// Renders one queued pending notice (ADR-0005) with a dismiss action. Reuses the popover's
/// existing SwiftUI style (`ControlsView`'s bordered-button convention) — no new component
/// library or design language introduced (architecture-map.md §Frontend).
struct NoticeBannerView: View {
    let notice: PendingNotice
    let onDismiss: () -> Void

    static let dismissButtonTitle = "Dismiss"

    /// The exact string `body` renders, non-private (review round 11, R11-6 — mirrors
    /// `SettingsView.timingNoteTexts`' pattern) so a test can assert body actually BINDS to this,
    /// not merely that `Self.text(for:)` computes the right thing in isolation: every existing
    /// copy test called `text(for:)` directly, so `body`'s own `Text(...)` argument could be
    /// swapped to a placeholder with the whole gate green.
    var displayText: String { Self.text(for: notice) }

    var body: some View {
        HStack {
            Text(displayText)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button(Self.dismissButtonTitle, action: onDismiss)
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
            // "Part of" (review round 3, H4): this is specifically the per-field fallback — every
            // valid field is preserved, only the invalid one(s) reset to Deep Work's number. The
            // round-2 fix (G9) reworded this away from "part of" to also cover a total read
            // failure, which made THIS branch's copy untrue of its own dominant case; the total
            // failure now has its own notice below.
            return "Part of your saved rhythm couldn't be used, so those values were reset to the Deep Work default."
        case .settingsUnreadable:
            // The total-read-failure case (review round 3, H4): nothing was read, so nothing was
            // preserved — distinct wording from `.corruptedSettings` above, which is a partial
            // fallback.
            return "Your saved rhythm couldn't be read, so Deep Work's defaults were used instead."
        case .historyUnavailable:
            return "Your history couldn't be opened and hasn't been discarded."
        }
    }
}
