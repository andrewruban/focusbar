import SwiftUI
import FocusCore

/// Renders the one pending post-session note prompt, if any (Flow G, AC-12). Reuses the popover's
/// existing bordered-button/quaternary-background style — the same convention `NoticeBannerView`
/// already established, no new component introduced. Submit/skip never activate or open any
/// window — this view lives entirely inside the popover that is already showing.
struct NotePromptView: View {
    let session: FocusSession
    let onSubmit: (String) -> Void
    let onSkip: () -> Void

    @State private var text = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Add a note for \"\(session.title ?? "your last focus")\"?")
                .font(.callout)
            TextField("What did you work on?", text: $text)
                .textFieldStyle(.roundedBorder)
                .onChange(of: text) { _, newValue in
                    if newValue.count > NotePromptModel.maxNoteLength {
                        text = String(newValue.prefix(NotePromptModel.maxNoteLength))
                    }
                }
            HStack {
                Spacer()
                Button("Skip", action: onSkip)
                    .buttonStyle(.borderless)
                Button("Save") { onSubmit(text) }
                    .buttonStyle(.borderedProminent)
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(10)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
        .padding([.horizontal, .top], 12)
    }
}
