import Foundation
import FocusCore
import FocusData

/// The passive, single-slot post-session note prompt (Flow G, AC-12/AC-13). "Unnoted" means no
/// `StoredSessionNote` row exists yet for that focus — a row with a nil `noteText` (an explicit
/// skip) already counts as resolved and is never re-offered.
@MainActor
@Observable
final class NotePromptModel {
    static let maxNoteLength = 200

    private let sessionStore: any SessionStoring
    private let enrichmentStore: any SessionEnrichmentStoring

    /// The oldest unnoted completed focus, or `nil` when none is owed — `refresh()` is the only
    /// writer. View-read, so not `@ObservationIgnored`.
    private(set) var pendingSession: FocusSession?

    init(sessionStore: any SessionStoring, enrichmentStore: any SessionEnrichmentStoring) {
        self.sessionStore = sessionStore
        self.enrichmentStore = enrichmentStore
    }

    /// Called when the popover opens (spec AC-12: "the next time the Engineer opens the popover").
    /// `sessionStore.loadHistory()` returns oldest-first (FocusData, T10) — the first entry with no
    /// resolution row is the one to offer.
    func refresh() async {
        guard let history = try? await sessionStore.loadHistory() else {
            pendingSession = nil
            return
        }
        for session in history.sessions {
            let resolved = (try? await enrichmentStore.noteResolutionStatus(for: session.id)) ?? true
            if !resolved {
                pendingSession = session
                return
            }
        }
        pendingSession = nil
    }

    /// Attaches `text` (capped, matching `FocusPickerModel`'s own 200-char input bound) to the
    /// pending session, then re-checks for the next-oldest one (AC-12's "becomes available the
    /// following time the popover opens" — here, immediately, since the slot is already open).
    func submit(_ text: String) async {
        guard let session = pendingSession else { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let capped = String(trimmed.prefix(Self.maxNoteLength))
        try? await enrichmentStore.attachNote(capped.isEmpty ? nil : capped, to: session.id)
        await refresh()
    }

    /// Permanent for this session — AC-12: "skipping is permanent... the prompt for it never
    /// returns."
    func skip() async {
        guard let session = pendingSession else { return }
        try? await enrichmentStore.attachNote(nil, to: session.id)
        await refresh()
    }
}
