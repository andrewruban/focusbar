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

/// The keys live in `FocusBarPreferenceKeys`, the one list a local-data reset clears
/// (app-chrome-settings AC-09); a literal here would be a key the reset could not see.
extension UserDefaults: NotePromptBoundaryStoring {
    private static let boundaryEstablishedKey = FocusBarPreferenceKeys.notePromptBoundaryEstablished
    private static let boundarySessionIDKey = FocusBarPreferenceKeys.notePromptBoundarySessionID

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
    /// is counted — CLAUDE.md: the coordinator is the only path to the store.
    ///
    /// Required, not optional (review round 7, R7-F2). It used to be `SessionPersistenceCoordinator?
    /// = nil`, with `attachNote` falling back to writing `enrichmentStore` directly when absent — a
    /// second path to the store that no failure counter saw, one omitted argument away from
    /// production. A unit test with no interest in the coordinator builds one over its own fake
    /// `enrichmentStore`; the write still reaches that fake, now through the coordinator.
    private let coordinator: SessionPersistenceCoordinator
    /// R2-F2's upgrade boundary — see `NotePromptBoundaryStoring`'s own doc.
    private let boundaryStore: any NotePromptBoundaryStoring

    /// The oldest unnoted completed focus, or `nil` when none is owed — `refresh()` is the only
    /// writer. View-read, so not `@ObservationIgnored`.
    private(set) var pendingSession: FocusSession?

    /// The in-flight `establishBoundaryIfNeeded()` call, if one is running — see that method's doc
    /// for the interleaving it exists to prevent (round 4, R4-F1). Not view-read.
    @ObservationIgnored private var boundaryEstablishment: Task<Void, Never>?

    /// Sessions resolved in memory only, because the store was non-durable when the Engineer
    /// submitted or skipped — see `attachNote`'s doc (round 4, R4-F2). Launch-scoped by design:
    /// there is no durable store to record them in, and on the next launch the store is either
    /// healthy (so the prompt legitimately returns for a note that never saved) or still broken
    /// (so this fills up again). Not view-read.
    @ObservationIgnored private var locallyResolved: Set<UUID> = []

    /// No parameter is defaulted (review round 7, R7-F2). `boundaryStore` defaulted to
    /// `UserDefaults.standard`; every call site in the repo already passed it, so — R6-F3's own
    /// reasoning, applied here — the default bought nothing but the chance that a new test writes
    /// its boundary keys into the shipped app's `com.focusbar.app` domain (the R4-F10 leak).
    init(
        sessionStore: any SessionStoring, enrichmentStore: any SessionEnrichmentStoring,
        coordinator: SessionPersistenceCoordinator,
        boundaryStore: any NotePromptBoundaryStoring
    ) {
        self.sessionStore = sessionStore
        self.enrichmentStore = enrichmentStore
        self.coordinator = coordinator
        self.boundaryStore = boundaryStore
    }

    /// Called when the popover opens (spec AC-12: "the next time the Engineer opens the popover").
    /// `sessionStore.loadHistory()` returns oldest-first (FocusData, T10) — the first entry with no
    /// resolution row is the one to offer, among the sessions `boundedEligibleSessions` allows.
    ///
    /// Also establishes the R2-F2 boundary if nothing has yet (idempotent safety net for a caller
    /// that never invokes `establishBoundaryIfNeeded()` explicitly, e.g. a narrower unit test). In
    /// production `AppComposition.makeLaunchRestoreTask` has already established it INSIDE the same
    /// Task that then calls `restore()`, so by the time this runs the boundary is settled and this
    /// is a no-op. Corrected (round 4, R4-F1): this used to cite `wirePersistence` as running
    /// "before `restore()`'s Task is even created", which was false at the production call site.
    /// See `establishBoundaryIfNeeded()`'s own doc.
    ///
    /// Note status is read for every candidate in ONE store call (`resolvedSessionIDs`). It used to
    /// be one call per session, in order, until an unresolved one turned up — and since nearly every
    /// session is resolved, that was one call per session in the history on every popover open:
    /// about 92 ms at 1000 sessions on the development machine (R2-F16; fix record
    /// `docs/features/session-flow/_fixes/2026-12-19-note-prompt-refresh-unbounded.md`). The history
    /// itself is still read whole, one fetch.
    ///
    /// A failed status read offers no prompt (R19-T1: a saved note must never be skipped over). The
    /// per-session loop treated each failed read as resolved and moved on; one failed batch read
    /// now offers nothing, which is that same rule applied to every candidate at once.
    func refresh() async {
        await establishBoundaryIfNeeded()
        guard let history = try? await sessionStore.loadHistory() else {
            pendingSession = nil
            return
        }
        // Locally-resolved sessions never come back this launch — see `locallyResolved`'s doc
        // (round 4, R4-F2). Removed before the store read: on a non-durable store the stored answer
        // is exactly the "still unresolved" that would re-offer the prompt.
        let candidates = boundedEligibleSessions(from: history.sessions)
            .filter { !locallyResolved.contains($0.id) }
        guard !candidates.isEmpty,
              let resolved = try? await enrichmentStore.resolvedSessionIDs(among: candidates.map(\.id))
        else {
            pendingSession = nil
            return
        }
        pendingSession = candidates.first { !resolved.contains($0.id) }
    }

    /// Establishes the R2-F2 upgrade boundary, once, ever.
    ///
    /// WHY IT MUST PRECEDE `restore()`. Originally this happened lazily inside `refresh()`, which
    /// production first calls from `MenuBarController.onWillShowPopover` — whenever the Engineer
    /// opens the popover, potentially long after launch. AC-08's own scenario (a focus reconciled
    /// during `restore()`, after the app was asleep or closed) lands a NEW session into history
    /// before the boundary has ever been set, and the old code then swallowed that very session INTO
    /// the boundary the first time the popover opened — breaking AC-08's "still becomes eligible for
    /// the post-session note prompt the next time the Engineer opens the popover" for exactly the
    /// case AC-08 exists to describe. Establishing the cutoff against the history as it stood at the
    /// END of the PREVIOUS run is what keeps a session reconciled THIS run from being mistaken for
    /// one that predates the feature.
    ///
    /// WHY A CALL ORDER IS NOT ENOUGH. Round 3 (R3-F3) moved the call into
    /// `AppComposition.wirePersistence` and this doc then claimed it ran "before `restore()`'s Task
    /// is even created". **That claim was false at the production call site** and round 4 (R4-F1)
    /// caught it: `applicationDidFinishLaunching` creates `restoreTask` first and only then spawns
    /// the Task that reaches `wirePersistence`. The boundary happened to land first solely because
    /// `restore()` suspends on `loadLiveSnapshot()` before it writes — a scheduling accident, one
    /// `await` away from silently reverting, with no test able to notice.
    ///
    /// The ordering is now a real happens-before edge instead: `AppComposition.makeLaunchRestoreTask`
    /// awaits this and only then calls `restore()`, inside one Task. See that function's doc.
    ///
    /// Reentrancy-safe (round 4, R4-F1 stage-2): the `guard` and the two writes are separated by an
    /// `await`, so two overlapping callers — `makeLaunchRestoreTask` at launch and `refresh()` from
    /// the first popover open — could both pass the guard, the later one overwriting the boundary
    /// with a history that by then includes a just-reconciled session. The in-flight `Task` makes
    /// the second caller await the first's result instead of racing it, which is what "once, ever"
    /// always claimed.
    ///
    /// THE GUARD IS PER-INSTANCE, AND THAT IS LOAD-BEARING (round 5, R5-F1). `boundaryEstablishment`
    /// serialises callers of THIS object only. Two `NotePromptModel`s over one `boundaryStore` share
    /// nothing but `notePromptBoundaryEstablished`, and that flag is not written until after the
    /// `await` below — so both pass the `guard` and both establish. Round 4 shipped exactly that:
    /// `makeLaunchRestoreTask` built its own model and `wirePersistence` built a second one. It
    /// landed on the same id only because the `SessionStore` actor happened to serve the second
    /// `loadHistory()` before `restore()`'s write — the scheduling accident R4-F1 was raised to
    /// remove, reintroduced by R4-F1's own fix. Measured at two establishment writes by
    /// `LaunchRestoreBoundaryOrderingTests.concurrentLaunchEstablishmentsEstablishTheBoundaryOnce`.
    ///
    /// So: **production must establish the boundary through ONE model.**
    /// `AppComposition.makeLaunchRestoreTask` is the only production construction: it builds the
    /// model and returns it as `LaunchRestore.notePrompt`. `applicationDidFinishLaunching` passes
    /// that value to `completeLaunchWiring`, which passes it to `wirePersistence`; both take
    /// `launchRestore` as a REQUIRED parameter, and `wirePersistence` has no model construction of
    /// its own. Omitting it at either hop is a compile error (`missing argument for parameter
    /// 'launchRestore' in call` — executed, review round 7, R7-F1). Round 6 wrote this paragraph
    /// claiming as much while `wirePersistence` still took a defaulted `notePrompt:` and rebuilt a
    /// model whenever it was omitted — a one-argument deletion round 7 proved compiled with the gate
    /// green. If you add a third establishment path, give it that same instance — do not build
    /// another model over the same store.
    func establishBoundaryIfNeeded() async {
        if let inFlight = boundaryEstablishment {
            await inFlight.value
            return
        }
        guard !boundaryStore.notePromptBoundaryEstablished else { return }
        let task = Task { @MainActor [sessionStore, boundaryStore] in
            let sessions = (try? await sessionStore.loadHistory().sessions) ?? []
            boundaryStore.notePromptBoundarySessionID = sessions.last?.id
            boundaryStore.notePromptBoundaryEstablished = true
        }
        boundaryEstablishment = task
        await task.value
    }

    /// The local-data reset's re-seed (app-chrome-settings ADR-0004): forgets the boundary and
    /// establishes it again against the history as it now stands — empty — so every session from
    /// here on is eligible for the prompt, as on a fresh install.
    ///
    /// The boundary pair is cleared through `boundaryStore` here, not only by the reset's
    /// preferences step: the two keys are the same (`FocusBarPreferenceKeys`), but this model's
    /// store is whatever it was given, and the "once, ever" guard must reopen for THIS store. The
    /// per-instance memo (`boundaryEstablishment`, R5-F1) is cleared too — after awaiting it, in
    /// case one is somehow still running — or the guard would return the old, finished task and
    /// never establish again. The R5-F1 rule still holds: this re-establishes through the one
    /// production instance, `LaunchRestore.notePrompt`; it builds no second model.
    func resetToFirstLaunch() async {
        if let inFlight = boundaryEstablishment { await inFlight.value }
        boundaryEstablishment = nil
        boundaryStore.notePromptBoundaryEstablished = false
        boundaryStore.notePromptBoundarySessionID = nil
        pendingSession = nil
        locallyResolved = []
        await establishBoundaryIfNeeded()
    }

    /// Applies the (by now already-established) R2-F2 boundary — see
    /// `establishBoundaryIfNeeded()`'s own doc for why establishing it is a separate, earlier step.
    /// A fresh install has no history yet, so `sessions.last` was `nil` when the boundary was
    /// established — the cutoff is "none", and every session from day one stays eligible, matching
    /// the feature's un-bounded behavior for a genuinely new user.
    private func boundedEligibleSessions(from sessions: [FocusSession]) -> [FocusSession] {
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

    /// `true` when the slot may be cleared — either the note genuinely saved, or the store is
    /// non-durable and there is nothing to retry.
    ///
    /// The non-durable branch (review round 4, R4-F2) exists because round 3's S2-F2 fix, correct in
    /// itself, made `attachNote` return failure for EVERY write once `markStoreNotDurable()` has
    /// fired. `submit`/`skip` clear the slot only on success, so the prompt for the same session
    /// re-rendered on every popover open with no way out, and each attempt incremented the failure
    /// counter — AC-12's "skip it in one action… skipping is permanent for that session" became
    /// unsatisfiable exactly when the Engineer could least afford a stuck modal.
    ///
    /// Resolving in memory is honest here because this very attempt raised the
    /// `.enrichmentWriteFailure` banner, reading **"Your note, task name, or sound setting couldn't
    /// be saved."**: `performEnrichmentWrite`'s durability guard calls
    /// `offerNoticeCandidate(.enrichmentWriteFailure)` before returning `.storeNotDurable`, and that
    /// notice outranks `.historyUnavailable` in `noticePriority`. The Engineer is therefore told the
    /// write failed, and a prompt that refuses to close adds no information to that — it only
    /// removes the one action AC-12 guarantees.
    ///
    /// Corrected (review round 7, R7-F7): this used to say the banner was "already on screen" when
    /// the prompt was answered. Not necessarily: `markStoreNotDurable()` queues only
    /// `.historyUnavailable`, so until some enrichment write is attempted the banner showing is the
    /// history one. The enrichment banner is raised by the attempt, not before it. One such attempt
    /// is `.taskNameRecord`, made when a manually started, titled focus's completed record is
    /// written: `SessionController.refresh` sets `manualIntentToRecord` only for
    /// `isGenuineCompletion && completingFocusWasManualStart`, and `isGenuineCompletion` needs an
    /// emitted session with `actual >= planned`. With overtime off that is the zero-crossing; with
    /// overtime on — the production default (`SessionController.mvpDefaults`,
    /// `SessionPersistenceCoordinator.deepWorkFallback`) — the zero-crossing only enters `.overtime`
    /// and emits nothing, and the record is written when the Engineer presses Finish or Convert to
    /// Break. On the restore and wake reconcile paths the coordinator falls back to the completed
    /// session's own title, which the engine leaves `nil` for a chained focus. So: not when a focus
    /// starts, not when it ends early, and not for a chained focus, whose inherited title goes to the
    /// session store through `performTitleWrite` instead. Corrected (review round 8, R8-F6: round 7
    /// named "a titled focus start" as the attempt; review round 9, R9-F8: round 8 said it happened
    /// when the focus "COMPLETES its planned length", which is false under the default overtime).
    ///
    /// Corrected (review round 5, R5-F8): this used to justify the branch by saying the banner tells
    /// the Engineer "this launch's writes will not survive quit". No banner says that. The copy
    /// above is the whole of it, and `.enrichmentWriteFailure` is deliberately not reworded to add a
    /// quit warning, because the same notice also covers an ordinary transient write failure against
    /// a perfectly durable store, where such a warning would be false. The honest claim — the write
    /// failed — is the one the banner actually makes, and it is enough to justify closing the slot.
    ///
    /// `locallyResolved` keeps it closed for the rest of the launch — deliberately NOT persisted,
    /// since there is no durable store to persist it to.
    @discardableResult
    private func attachNote(_ text: String?, to sessionID: UUID) async -> Bool {
        switch await coordinator.attachNote(text, to: sessionID) {
        case .saved:
            return true
        case .storeNotDurable:
            locallyResolved.insert(sessionID)
            return true
        case .failed:
            return false
        }
    }
}
