import Foundation
import FocusCore
import FocusData

/// Where `NotePromptModel` tracks the R2-F2 upgrade boundary — deliberately NOT routed through
/// `SessionPersistenceCoordinator`/SwiftData: CLAUDE.md's "only path to the store" rule governs
/// durable SESSION/SETTINGS data, and this marker is closer to a feature flag (one Bool + one
/// optional id, established once, never revised) than session data. The first use of `UserDefaults`
/// in this codebase — noted here explicitly rather than silently, since every other piece of
/// app-layer state so far has lived behind the coordinator. Injectable so a test controls it without
/// touching the real `UserDefaults.standard` (mirrors `Clock`/`UserNotificationCentering`'s own
/// injection pattern elsewhere in this app).
protocol NotePromptBoundaryStoring: AnyObject {
    var notePromptBoundaryEstablished: Bool { get set }
    var notePromptBoundarySessionID: UUID? { get set }
}

extension UserDefaults: NotePromptBoundaryStoring {
    private static let boundaryEstablishedKey = "session-flow.notePromptBoundaryEstablished"
    private static let boundarySessionIDKey = "session-flow.notePromptBoundarySessionID"

    var notePromptBoundaryEstablished: Bool {
        get { bool(forKey: Self.boundaryEstablishedKey) }
        set { set(newValue, forKey: Self.boundaryEstablishedKey) }
    }

    var notePromptBoundarySessionID: UUID? {
        get { string(forKey: Self.boundarySessionIDKey).flatMap(UUID.init(uuidString:)) }
        set { set(newValue?.uuidString, forKey: Self.boundarySessionIDKey) }
    }
}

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
    /// R2-F2's upgrade boundary — see `NotePromptBoundaryStoring`'s own doc.
    private let boundaryStore: any NotePromptBoundaryStoring

    /// The oldest unnoted completed focus, or `nil` when none is owed — `refresh()` is the only
    /// writer. View-read, so not `@ObservationIgnored`.
    private(set) var pendingSession: FocusSession?

    init(
        sessionStore: any SessionStoring, enrichmentStore: any SessionEnrichmentStoring,
        coordinator: SessionPersistenceCoordinator? = nil,
        boundaryStore: any NotePromptBoundaryStoring = UserDefaults.standard
    ) {
        self.sessionStore = sessionStore
        self.enrichmentStore = enrichmentStore
        self.coordinator = coordinator
        self.boundaryStore = boundaryStore
    }

    /// Called when the popover opens (spec AC-12: "the next time the Engineer opens the popover").
    /// `sessionStore.loadHistory()` returns oldest-first (FocusData, T10) — the first entry with no
    /// resolution row is the one to offer, among the sessions `boundedEligibleSessions` allows.
    func refresh() async {
        guard let history = try? await sessionStore.loadHistory() else {
            pendingSession = nil
            return
        }
        for session in boundedEligibleSessions(from: history.sessions) {
            let resolved = (try? await enrichmentStore.noteResolutionStatus(for: session.id)) ?? true
            if !resolved {
                pendingSession = session
                return
            }
        }
        pendingSession = nil
    }

    /// Establishes (once, ever) and applies the R2-F2 upgrade boundary. On the very FIRST call —
    /// `boundaryEstablished` starts `false` on both a fresh install and an upgrade from a
    /// pre-session-flow version, since neither has ever set it — the LAST (most recent) entry in
    /// the oldest-first list becomes the cutoff: everything up to and including it predates this
    /// feature's first popover-open and is permanently excluded, so an upgrader with N historical
    /// sessions is never asked to clear N backlogged prompts one popover-open at a time (the
    /// exact flood AC-12 exists to bound). A fresh install has no history yet, so `sessions.last`
    /// is `nil` — the boundary is established as "none", and every session from day one stays
    /// eligible, matching the feature's un-bounded behavior for a genuinely new user. Established
    /// only ONCE: a later session completing after the boundary was set must not silently BECOME
    /// the new boundary on some future call — `notePromptBoundaryEstablished` guards exactly that.
    private func boundedEligibleSessions(from sessions: [FocusSession]) -> [FocusSession] {
        if !boundaryStore.notePromptBoundaryEstablished {
            boundaryStore.notePromptBoundarySessionID = sessions.last?.id
            boundaryStore.notePromptBoundaryEstablished = true
        }
        guard let boundaryID = boundaryStore.notePromptBoundarySessionID else { return sessions }
        guard let boundaryIndex = sessions.firstIndex(where: { $0.id == boundaryID }) else {
            // The boundary session no longer appears in history at all (e.g. a future pruning
            // feature) — nothing left to exclude by; fail open to "everything eligible" rather
            // than accidentally hiding real, in-bounds sessions.
            return sessions
        }
        return Array(sessions[(boundaryIndex + 1)...])
    }

    /// Attaches `text` (capped, matching `FocusPickerModel`'s own 200-char input bound) to the
    /// pending session, then, ONLY on a successful write, clears the slot WITHOUT re-querying
    /// (review session-flow F5) — AC-12's "becomes available the FOLLOWING TIME the popover opens"
    /// means exactly that: the next-oldest unnoted focus's prompt must not appear in this same
    /// still-open popover. `refresh()` runs again only from `MenuBarController.onWillShowPopover`,
    /// on the next open.
    ///
    /// A FAILED write (round 2, R2-F9) leaves the prompt open with the Engineer's typed text
    /// intact instead of silently discarding it — mirrors `NotificationSoundSettingsModel.setSoundMuted`'s
    /// own "only commit on success" rule (F9's original fix), which this same fix commit had applied
    /// to the mute toggle but not here, the one path spec §7 names a zero-tolerance
    /// "Note-loss incidents: target 0" KPI for.
    func submit(_ text: String) async {
        guard let session = pendingSession else { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let capped = String(trimmed.prefix(Self.maxNoteLength))
        if await attachNote(capped.isEmpty ? nil : capped, to: session.id) {
            pendingSession = nil
        }
    }

    /// Permanent for this session — AC-12: "skipping is permanent... the prompt for it never
    /// returns." Clears the slot without re-querying, same reasoning as `submit` above (F5); same
    /// only-on-success gate (R2-F9) — a failed skip must be retryable too, not silently treated as
    /// if it had gone through.
    func skip() async {
        guard let session = pendingSession else { return }
        if await attachNote(nil, to: session.id) {
            pendingSession = nil
        }
    }

    @discardableResult
    private func attachNote(_ text: String?, to sessionID: UUID) async -> Bool {
        if let coordinator {
            return await coordinator.attachNote(text, to: sessionID)
        }
        do {
            try await enrichmentStore.attachNote(text, to: sessionID)
            return true
        } catch {
            return false
        }
    }
}
