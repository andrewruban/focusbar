import Foundation

/// The persistence port (sad.md §5, ADR-0002/0003). Mirrors the `Clock` port's shape: a protocol
/// here, an adapter (`FocusData`'s `SessionStore`) outside the core, constructor-injected at the
/// composition root. Only `FocusCore` domain types and primitives appear in the signature — no
/// SwiftData, no Foundation persistence types.
///
/// `recordCompletedFocus(_:advancingTo:)` is deliberately a single call, not two — splitting it
/// into a separate "append" and "advance" would reopen the race window ADR-0002 exists to close.
public protocol SessionStoring: Sendable {
    /// The retained live snapshot, or `nil` if none was ever stored (a fresh install — distinct
    /// from a stored-but-unreadable snapshot, which throws).
    func loadLiveSnapshot() async throws -> Snapshot?

    /// Upsert the live snapshot — a plain state-transition write. Never inserts a second row.
    ///
    /// `markingPending` sets one notice flag **in the same commit** as the snapshot. That is
    /// ADR-0005's reason for keeping notices in the store rather than `UserDefaults`: a restore
    /// that advanced the snapshot and then wrote the banner separately could lose the banner to a
    /// hard kill landing between the two writes, leaving the session restored but unannounced
    /// (AC-01: the confirmation "is never discarded unseen"). Pass `nil` for a plain write.
    func saveLiveSnapshot(_ snapshot: Snapshot, markingPending notice: PendingNotice?) async throws

    /// Append a completed focus and advance the live snapshot past it, atomically — the one
    /// operation ADR-0002 relies on to make "exactly once" structural rather than earned by
    /// dedupe logic. `markingPending` joins that same commit, per `saveLiveSnapshot`.
    func recordCompletedFocus(
        _ session: FocusSession,
        advancingTo snapshot: Snapshot,
        markingPending notice: PendingNotice?
    ) async throws

    /// The completed-focus history, plus whether any row failed to decode (AC-05b) — a damaged
    /// row is excluded from `sessions`, never surfaced as a thrown error that would abort restore.
    func loadHistory() async throws -> HistoryLoadResult

    /// Set or clear a pending-notice flag (ADR-0005). Corrected (review round 17, stage-2): this
    /// said "one of the four" when `PendingNotice` had four cases — a literal count that had
    /// already gone stale once by round 3, S2-F8. Verify against `PendingNotice.allCases`/
    /// `.isDurable`, never against a remembered count: a conformer is not required to durably
    /// persist every case — see `PendingNotice.isDurable`'s own doc. A non-throwing return here is
    /// proof of durability ONLY for a notice where `isDurable` is `true`; for the others, a
    /// conformer may legitimately no-op.
    func setNoticePending(_ notice: PendingNotice, _ isPending: Bool) async throws

    /// The currently pending notices.
    func pendingNotices() async throws -> Set<PendingNotice>

    /// Updates ONLY the `title` of an already-recorded session, identified by `id` — never its
    /// `planned`/`actual`/`overtime`, and never inserts a row (a `sessionID` with no existing row
    /// is a silent no-op). Added for session-flow's chained-intent persistence (review round 2,
    /// R2-F3): `FocusSession.title` is cleared by the engine for every chained/auto-started focus
    /// (`Transitions.swift`'s `openFocus`, an intentional part of the frozen engine contract — a
    /// chain carries no title across the API boundary), so the app layer records the Engineer's
    /// inherited intent onto the already-written row AFTER `recordCompletedFocus` lands, through
    /// this one narrow, additional call — never by constructing a `FocusSession` with a title the
    /// engine did not actually emit (that would violate `FocusSession.title`'s own "immutable for
    /// the session's life" doc, AC-19) and never by writing through `SessionEnrichmentStoring`
    /// (`SessionEnrichmentStore`'s own doc states enrichment writes must never touch
    /// `StoredFocusSession`, specifically so a later re-reconcile can never clobber an attached
    /// note, AC-13 — the same boundary would apply to a title write).
    ///
    /// **Every conformer must implement this explicitly, and this port must never carry a default
    /// implementation of it** — see the note where the default used to live, below.
    ///
    /// Corrected (review round 5, R5-F2). This used to add "and the signature must match `async
    /// throws` exactly… an `actor` whose version is sync `throws` does not witness the requirement".
    /// That is **false**, and the shipping code disproves it: `FocusData`'s `SessionStore` is an
    /// `actor` declaring this `throws` — synchronously — and it witnesses the requirement, compiles,
    /// and is the live implementation (`SessionStoreUpdateTitleTests` executes it). Swift lets an
    /// `async` requirement be witnessed by a synchronous member. The same is true of every other
    /// member of that adapter and of `SettingsStore`.
    ///
    /// The real rule is the narrower one above: a protocol-extension default can win witness
    /// selection over an actor-isolated synchronous member, so the danger is the *existence of a
    /// default*, not the signature's shape. Stated precisely because the wrong version would send
    /// the next conformer author "fixing" four adapters that are already correct.
    func updateSessionTitle(_ title: String, for sessionID: UUID) async throws
}

public extension SessionStoring {
    /// The plain-write spelling — the common case, where no notice is owed.
    func saveLiveSnapshot(_ snapshot: Snapshot) async throws {
        try await saveLiveSnapshot(snapshot, markingPending: nil)
    }

    /// The plain-record spelling — the common case, where no notice is owed.
    func recordCompletedFocus(_ session: FocusSession, advancingTo snapshot: Snapshot) async throws {
        try await recordCompletedFocus(session, advancingTo: snapshot, markingPending: nil)
    }

    // NO default `updateSessionTitle` here, deliberately — and do not "restore" one for
    // convenience (review round 4, R4-F3/R4-F14).
    //
    // There WAS one, a silent `{}`. Round 4's stage-2 pass flagged it as a fourth
    // "reports success on a write that didn't happen" door and judged it unreachable in production
    // because `SessionStore` implements the method. **It was not unreachable — it was the live
    // behaviour.** The default extension won witness selection over `SessionStore`'s actor-isolated
    // implementation, so every production title write went to `{}`.
    //
    // (Round 4 recorded the cause as a signature mismatch — that `SessionStore`'s synchronous
    // `throws` could not witness an `async throws` requirement. Round 5 (R5-F2) showed that is not
    // so: with the default gone, that exact signature witnesses the requirement and runs. The cause
    // was the default's presence, full stop.) AC-14's "each chained focus carries the same intent forward" never
    // persisted at all, and nothing noticed for four review rounds because every test of that path
    // used `SpySessionStoring` — which happens to declare `async throws`, matching exactly, so the
    // spy ran real code while the shipping adapter ran none. Measured by instrumenting the adapter:
    // it never printed.
    //
    // Without a default, that mismatch is a compile error instead of a silent no-op. That is the
    // whole point: this port's conformers are few and all in-repo, so the cost of an explicit
    // implementation is one line, and the cost of a silent one was a broken acceptance criterion
    // that survived four rounds of review.
}

/// The notice kinds a `SessionPersistenceCoordinator` can queue (ADR-0005, spec AC-01/05/05b/10).
/// Queued, not timed — each waits for the next popover open. Verify a change against
/// `PendingNotice.allCases`, not against a remembered count — a fixed number here has gone stale
/// before (review round 2, G15).
public enum PendingNotice: Sendable, Hashable, CaseIterable {
    case restoreBanner
    case unrestorableState
    case damagedHistory
    case writeFailure
    /// settings-presets T6, AC-10 (settings variant): a settings write that could not be made
    /// durable — distinct from `writeFailure` (the session one) so a broken settings write is
    /// never read as, and never masks, a session-loss warning.
    case settingsWriteFailure
    /// settings-presets T7, AC-04b: a stored rhythm read back at launch had one or more FIELDS
    /// fail the same floor rule the settings window enforces on input — the other fields, and both
    /// toggles, are left exactly as stored; only the invalid field(s) fall back to Deep Work's
    /// number, and this notice says so ("part of"). Distinct from `unrestorableState` (a whole
    /// *session* reset) and from `settingsUnreadable` below (nothing at all could be read) — this
    /// one is specifically the partial case (review round 3, H4: an earlier copy fix collapsed
    /// this case's wording into the total-failure one, making it untrue of its own dominant branch).
    case corruptedSettings
    /// settings-presets T7, AC-04b (review round 3, H4): the stored rhythm could not be READ AT
    /// ALL at launch (`loadSettings()` threw) — nothing was read, so nothing was preserved; the
    /// Engineer is offered Deep Work's full rhythm outright. Distinct from `corruptedSettings`
    /// above (a partial, field-level fallback): conflating the two under one case's copy made the
    /// per-field branch claim a total reset that never happened.
    case settingsUnreadable
    /// settings-presets T8, AC-11 (misattribution fix): the stored history could not be opened or
    /// brought up to date on launch (an unopenable on-disk container, or a migration that failed
    /// or overran its budget), and has NOT been discarded — the app fell back to an in-memory
    /// store for this launch only. Replaces the pre-existing misattribution that reused
    /// `writeFailure`'s "current session may not be saved" text for this case, which is a
    /// different failure with a different truth (spec §1: "the gap is misattribution, not
    /// silence").
    case historyUnavailable
    /// session-flow (review F7): a note-attach, sound-mute, or recent-task-history write that could
    /// not be made durable — distinct from `writeFailure` (the session-snapshot one) and
    /// `settingsWriteFailure` (the rhythm one), so a broken enrichment write is never read as, and
    /// never masks, either of those. Memory-only, same shape as the three settings-presets notices
    /// above: `SessionEnrichmentStoring` has no notice column of its own.
    case enrichmentWriteFailure

    /// Whether a `SessionStoring` conformer is expected to durably record this flag across a
    /// relaunch (review round 17, stage-2). `SessionStore` (`FocusData`) durably backs only the
    /// first four cases above; the remaining five (settings-presets T6/T7/T8, session-flow F7) are
    /// memory-only for this launch by design (ADR-0005's "degrade to in-memory for this session" —
    /// there is no column for them on the stored row, and `setNoticePending` documents itself as a
    /// deliberate no-op there). A caller must not treat `setNoticePending`'s non-throwing return as
    /// proof of durability for a notice where this is `false` — `SessionPersistenceCoordinator.queueNotice`
    /// checks this before ever calling `setNoticePending`, rather than relying on every future call
    /// site remembering which ones are which.
    public var isDurable: Bool {
        switch self {
        case .restoreBanner, .unrestorableState, .damagedHistory, .writeFailure: return true
        case .settingsWriteFailure, .corruptedSettings, .settingsUnreadable, .historyUnavailable,
             .enrichmentWriteFailure:
            return false
        }
    }
}

/// The result of a history load: the readable records, plus whether at least one row was
/// excluded for failing to decode (AC-05b) — row-level isolation, never an all-or-nothing throw.
public struct HistoryLoadResult: Sendable, Equatable {
    public let sessions: [FocusSession]
    public let hadDamagedRecords: Bool

    public init(sessions: [FocusSession], hadDamagedRecords: Bool) {
        self.sessions = sessions
        self.hadDamagedRecords = hadDamagedRecords
    }
}
