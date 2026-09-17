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
    /// Routes note-attach writes through the coordinator (review session-flow F7) so a failed write
    /// is counted — CLAUDE.md: the coordinator is the only path to the store. `nil` only in a model
    /// built directly for a narrower unit test (every existing call site keeps compiling unchanged,
    /// the same optional-with-nil-default pattern this coordinator's own `settingsStore`/
    /// `enrichmentStore` already use); `wirePersistence` (T14) always supplies a real one.
    private let coordinator: SessionPersistenceCoordinator?

    /// The oldest unnoted completed focus, or `nil` when none is owed — `refresh()` is the only
    /// writer. View-read, so not `@ObservationIgnored`.
    private(set) var pendingSession: FocusSession?

    init(
        sessionStore: any SessionStoring, enrichmentStore: any SessionEnrichmentStoring,
        coordinator: SessionPersistenceCoordinator? = nil
    ) {
        self.sessionStore = sessionStore
        self.enrichmentStore = enrichmentStore
        self.coordinator = coordinator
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
    /// pending session, then clears the slot WITHOUT re-querying (review session-flow F5) — AC-12's
    /// "becomes available the FOLLOWING TIME the popover opens" means exactly that: the next-oldest
    /// unnoted focus's prompt must not appear in this same still-open popover. `refresh()` runs
    /// again only from `MenuBarController.onWillShowPopover`, on the next open.
    func submit(_ text: String) async {
        guard let session = pendingSession else { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let capped = String(trimmed.prefix(Self.maxNoteLength))
        await attachNote(capped.isEmpty ? nil : capped, to: session.id)
        pendingSession = nil
    }

    /// Permanent for this session — AC-12: "skipping is permanent... the prompt for it never
    /// returns." Clears the slot without re-querying, same reasoning as `submit` above (F5).
    func skip() async {
        guard let session = pendingSession else { return }
        await attachNote(nil, to: session.id)
        pendingSession = nil
    }

    private func attachNote(_ text: String?, to sessionID: UUID) async {
        if let coordinator {
            await coordinator.attachNote(text, to: sessionID)
        } else {
            try? await enrichmentStore.attachNote(text, to: sessionID)
        }
    }
}
