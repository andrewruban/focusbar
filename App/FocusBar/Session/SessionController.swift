import Foundation
import Observation
import FocusCore

/// The central observation seam (ADR-0001): a single `@Observable @MainActor` owner that mutates
/// the value-type `TimerEngine` and re-publishes `state` after every command. Confining all engine
/// access to the main actor satisfies the engine contract's one-actor rule (contract §4). The async
/// tick loop (T3), the state-valid action set (T4), and the display title (T5) attach in later tasks.
@Observable
@MainActor
final class SessionController {

    /// The engine's current state, re-read after each command. SwiftUI + the status item observe this.
    private(set) var state: TimerState

    /// The owned value-type engine. Private — callers drive it only through the wrappers below.
    /// `@ObservationIgnored` — mutated on every command and every tick (i.e. once per second while
    /// counting), and no view reads it directly; views observe `state` above instead (round 13,
    /// F145 — see `SessionPersistenceCoordinator.lastCase`'s doc for the rule this follows; in this
    /// type the one view-read property the rule exempts is `state`, not `pendingNotice`).
    @ObservationIgnored
    private var engine: TimerEngine

    /// The tick cadence while counting (spec §6 NFR ≤1s). Injectable so tests use a short interval.
    private let tickInterval: Duration

    /// The async tick loop (ADR-0002). Non-nil **only** while a segment is counting; cancelled and
    /// released the instant the state stops counting, so no wakeup is retained (the 0-idle-cost NFR).
    @ObservationIgnored private var tickTask: Task<Void, Never>?

    /// Where a state change originated. The persistence coordinator has to tell an Engineer-issued
    /// command from a routine timer tick, because its two callers ask two DIFFERENT questions of
    /// the same event: `performWakeRealignment` asks "was a write owed during my read?" (a
    /// case-crossing tick owes one) while `restore()` asks "did the Engineer act during my read?"
    /// (a tick is not the Engineer). One counter answering both produced six rounds of findings —
    /// see `SessionPersistenceCoordinator.owedWriteGeneration` / `userCommandGeneration`
    /// (review 2026-08-06 round 10, F112).
    ///
    /// A controlled `reconcile` has no case here: it is filtered out earlier by the coordinator's
    /// `isApplyingControlledReconcile` flag, so it never reaches an origin check. Every consumer
    /// switches over this enum exhaustively rather than comparing with `==`, so adding a case is a
    /// compile error at each place that must decide what it means (global-hotkeys ADR-0003).
    enum StateChangeOrigin {
        /// An Engineer-issued command from the popover or a notification action — every
        /// `SessionController` method except `tick()`, called outside `issuingFromShortcut(_:)`.
        case command
        /// The tick loop firing. Advances state truthfully, but nobody asked it to.
        case timer
        /// An Engineer-issued command from a global-shortcut press — the same methods as
        /// `.command`, called inside `issuingFromShortcut(_:)`. Still the Engineer acting (the
        /// coordinator counts it for the restore arbitration), but it must not raise the
        /// notification-permission request (global-hotkeys AC-13).
        case shortcut
    }

    /// Names the segment the timer is in: moves once whenever a new segment begins (or the current
    /// one ends), on every path — a command, a tick, a `reconcile` — and never on a command or a
    /// tick within a segment (a tick counting down, a pause, a resume, a focus rolling into
    /// overtime). The one exception is `reconcile` (launch restore, wake): it always moves it, even
    /// when it lands back in the segment it left, because it cannot tell that apart from a new
    /// segment of the same case — so a pending finish lapses across a wake. A global-shortcut
    /// "press again to finish" request records it when armed and lapses when it moves
    /// (global-hotkeys ADR-0002, AC-05), so a second press can never finish a segment the first
    /// press did not see. Observable — not `@ObservationIgnored` — because the shortcut controller
    /// watches it through observation tracking to dismiss a lapsed request at once.
    private(set) var segmentGeneration = 0

    /// The origin a command's `refresh()` reports when it does not name one. `.command` except for
    /// the synchronous extent of `issuingFromShortcut(_:)`. `@ObservationIgnored`: no view reads it.
    @ObservationIgnored private var commandOrigin: StateChangeOrigin = .command

    /// Runs `body` — one or more ordinary commands — with their state changes reported as
    /// `.shortcut`. Scoped rather than a per-method parameter so no command method needs a second
    /// signature, and restored by `defer` so a command that is refused (and emits nothing) cannot
    /// leak the origin into the next popover command.
    @discardableResult
    func issuingFromShortcut<T>(_ body: () -> T) -> T {
        let previous = commandOrigin
        commandOrigin = .shortcut
        defer { commandOrigin = previous }
        return body()
    }

    /// The persistence observation seam (session-persistence, T6): called after every `refresh()`
    /// with the new state, any record the triggering command emitted, and where the change came
    /// from. `nil` by default so existing call sites/tests need no change;
    /// `SessionPersistenceCoordinator.attach(to:)` sets it.
    @ObservationIgnored var onStateChange: ((TimerState, FocusSession?, StateChangeOrigin) -> Void)?

    init(clock: any Clock, tickInterval: Duration = .seconds(1)) {
        let engine = TimerEngine(clock: clock)
        self.engine = engine
        self.state = engine.state
        self.tickInterval = tickInterval
    }

    deinit { tickTask?.cancel() }

    // MARK: Commands — wrap the engine surface (contract §2): mutate, then re-read `state`.

    /// Start a focus of the picked duration — a one-shot override (T11, AC-08): `focusDuration`
    /// reaches the engine untouched and is never written to the stored rhythm, while the other
    /// five values come from whatever was last committed/loaded (`lastAppliedSettings`, seeded at
    /// launch and refreshed by every `applyCommittedSettings` call). Falls back to the fixed MVP
    /// defaults only if nothing has ever been applied yet (a controller used standalone, e.g. in
    /// a test that never seeds a rhythm) — production always seeds this at launch (T14). A
    /// non-positive duration is guarded in the picker (T7); should one slip through, the engine
    /// throws (AC-07) and the caught error leaves the state — and every override/settings-forwarding
    /// bookkeeping field below — genuinely unchanged (review round 7, R7-8: the mutations that used
    /// to follow `try?` unconditionally now sit behind the success path only). `engine.updateSettings(base)`
    /// immediately after `start` un-latches the override from the engine's *live* settings — the
    /// current segment already froze the overridden duration at `start`, but without this call the
    /// override would keep feeding `startNext()`/auto-start for the rest of the cycle (review
    /// 2026-08-22, F1).
    func start(focusDuration: Duration, title: String?) {
        // Refused before anything is read or mutated while a reset holds the latch — see
        // `takeStartLatch()`. Returning before `refresh()` also means no state change is emitted, so
        // the coordinator has nothing to write for a start that did not happen.
        guard startLatch == nil else { return }
        // The un-seeded fallback's focus duration must NEVER be the override itself — production
        // always seeds `lastAppliedSettings` before any `start` can be reached (T14's `wirePersistence`
        // guarantee), but if it somehow weren't, using `focusDuration` here would re-latch the very
        // override this method exists to un-latch below, via `updateSettings(base)` (review round 2,
        // G12 — the same class of bug F1 fixed, in this narrower fallback path).
        let base = lastAppliedSettings ?? .mvpDefaults(focusDuration: RhythmPreset.deepWork.focusDuration)
        let settings = AppSettings(
            focusDuration: focusDuration,
            shortBreakDuration: base.shortBreakDuration,
            longBreakDuration: base.longBreakDuration,
            focusesBeforeLongBreak: base.focusesBeforeLongBreak,
            overtimeEnabled: base.overtimeEnabled,
            autoStartEnabled: base.autoStartEnabled
        )
        do {
            try engine.start(settings: settings, title: title)
        } catch {
            return
        }
        engine.updateSettings(base)
        refresh()
        // Set AFTER `refresh()` (which resets it to `false` on this case change, along with every
        // other segment-start bookkeeping): a deliberate per-focus choice (AC-08), not a sign the
        // stored rhythm changed while the app was closed — `restoredValuesDiffering` must not report
        // it as an AC-09 "restored difference" (review round 2, G3).
        isOneShotOverrideSegment = (focusDuration != base.focusDuration)
        // Also set AFTER `refresh()`, for the identical reason: a genuine new-segment boundary just
        // reset `currentFocusIsManualStart` to `false` (the chained default) inside `refresh()`
        // itself — this is the manual override (AC-14's "until the Engineer manually starts a focus
        // with a different (or blank) intent"). `title` may itself be `nil` (a deliberate blank
        // intent), which correctly breaks the chain to "no intent" rather than leaving the prior
        // run's name displayed.
        inheritedIntent = title
        currentFocusIsManualStart = true
        displayedIntent = inheritedIntent
    }

    func pause() { engine.pause(); refresh() }
    func resume() { engine.resume(); refresh() }
    /// Refused while a reset holds the latch (`takeStartLatch()`), before `refresh()`, so a refused
    /// call emits no state change.
    func startNext() {
        guard startLatch == nil else { return }
        try? engine.startNext(); refresh()
    }
    func cancel() { engine.cancel(); refresh() }

    /// End the current segment early (AC-04 reconciled edge, sad §11): a running **focus** records a
    /// partial session (`endFocus`), a running **break** is discarded to idle (`cancel`, the engine
    /// has no end-break-record command). A no-op in any other state.
    func endEarly() {
        switch state {
        case .focus: endFocus()
        case .breakRunning: cancel()
        default: break
        }
    }

    /// Dispatch a state-valid action to its engine command. `start` is excluded — it needs the
    /// picked duration + title and is issued via `start(focusDuration:title:)` from the picker (T7).
    /// `.startNext` reaches the latch check inside `startNext()`, so the popover's button and a
    /// notification action are refused alike while a reset holds the latch.
    func perform(_ action: SessionAction) {
        switch action {
        case .start: break
        case .pause: pause()
        case .resume: resume()
        case .endEarly: endEarly()
        case .stop: cancel()
        case .finishOvertime: finishOvertime()
        case .convertToBreak: convertToBreak()
        case .startNext: startNext()
        }
    }

    /// The commands valid in the current state — the popover (T8) renders only these (AC-04).
    var validActions: Set<SessionAction> { SessionAction.validActions(for: state) }

    // MARK: Session-start latch (app-chrome-settings ADR-0003)

    /// Proof of holding the session-start latch. Only `takeStartLatch()` makes one, and only the
    /// token that took the latch releases it, so a stale token — one from a reset that already
    /// finished — cannot release a later reset's latch.
    struct StartLatchToken: Equatable {
        fileprivate let id = UUID()
    }

    /// The token of the current holder, `nil` when nobody holds the latch. `@ObservationIgnored`:
    /// no view reads it — the reset alerts are driven by the reset sequence, not by this.
    @ObservationIgnored private var startLatch: StartLatchToken?

    /// Whether a reset currently holds the latch.
    var isStartLatched: Bool { startLatch != nil }

    /// Takes the latch, or returns `nil` if it is already held. While it is held, every command
    /// that starts a segment — `start(focusDuration:title:)`, `startNext()` and `perform(.startNext)`,
    /// the routes the popover and notification actions use — is refused without touching the
    /// engine. Nothing else is: Pause, Resume and Stop keep working (ADR-0003 rejects a maintenance
    /// mode that would refuse them).
    ///
    /// The reset takes it on the main actor at confirmation, before its first `await`, and holds it
    /// until its last step, so no session can begin between the "no session in progress" check and
    /// the store being emptied (spec AC-12). The engine itself is untouched: FocusCore is frozen,
    /// and the latch is a property of who may command it, not of the timer.
    func takeStartLatch() -> StartLatchToken? {
        guard startLatch == nil else { return nil }
        let token = StartLatchToken()
        startLatch = token
        return token
    }

    /// Releases the latch if `token` is the one that holds it; any other token does nothing.
    func releaseStartLatch(_ token: StartLatchToken) {
        guard startLatch == token else { return }
        startLatch = nil
    }

    /// The one timer-driven entry point — `origin: .timer`, so the persistence coordinator does not
    /// mistake a tick for Engineer input (F112). Every other command defaults to `.command`.
    @discardableResult func tick() -> FocusSession? {
        // Auto-start is read live only when a counting segment (focus/break) actually completes and
        // the engine decides what comes next (contract §2.2) — not when a focus merely rolls into
        // overtime, which reads `overtimeEnabled`, not `autoStartEnabled`, and consults nothing.
        // `newCase != priorCase` is load-bearing (review round 3, H1): without it, an ORDINARY tick
        // that merely counts down within the same `.focus`/`.breakRunning` segment (case unchanged)
        // satisfied the old focus/break clauses too, re-baselining `autoStartInEffectAtSegmentStart`
        // roughly once a second and clearing AC-07's note before its boundary ever arrived.
        let priorCase = segmentCase(of: state)
        let e = engine.tick()
        let newCase = segmentCase(of: engine.state)
        let consulted = newCase != priorCase && ((priorCase == .focus && newCase != .overtime) || priorCase == .breakRunning)
        refresh(emitting: e, origin: .timer, consultsAutoStart: consulted)
        return e
    }
    @discardableResult func endFocus() -> FocusSession? { let e = engine.endFocus(); refresh(emitting: e); return e }
    @discardableResult func finishOvertime() -> FocusSession? {
        // Only valid from `.overtime`; always resolves via a decision that reads live
        // `autoStartEnabled` (contract §2.2: "record → awaitingNext; or chain if auto-start on").
        let e = engine.finishOvertime()
        refresh(emitting: e, consultsAutoStart: true)
        return e
    }
    @discardableResult func convertToBreak() -> FocusSession? { let e = engine.convertToBreak(); refresh(emitting: e); return e }

    // MARK: Settings forwarding (T9, AC-06/AC-07)

    /// True while the running segment's latched values (duration/threshold/overtime) differ from
    /// what was last committed — AC-06's "applies from the next segment" note shows only while
    /// this is true. `false` whenever no segment is active.
    ///
    /// A **computed** property, re-evaluated against the live latched values on every read, rather
    /// than a flag written once inside `applyCommittedSettings` and never revisited: the stored-flag
    /// shape left the note showing forever once set, because nothing re-checked it once the next
    /// segment actually latched the new values and the difference it described had genuinely
    /// resolved (review 2026-08-22, F2). Computing it fresh each time is self-clearing: once
    /// `snapshot().latched` catches up to `lastAppliedSettings`, this returns `false` with no extra
    /// bookkeeping.
    ///
    /// Also gated PER FIELD on `isLiveEdited(_:applied:)` (review round 2, G2/G3; per-field, review
    /// round 5, NEW-2; value-based, review round 7, R7-1): the raw diff above is equally true right
    /// after a launch seed restoring a rhythm that changed while the app was closed, or right after
    /// a one-shot override (AC-08) — neither is an Engineer edit made THIS run, so without the gate
    /// this note falsely claimed a live edit was queued in both cases.
    var hasPendingSegmentRhythmChange: Bool {
        guard hasActiveSegment, let applied = lastAppliedSettings else { return false }
        let latched = snapshot().latched
        return isLiveEdited(.focusDuration, applied: applied) && applied.focusDuration != latched.focusDuration ||
            isLiveEdited(.shortBreakDuration, applied: applied) && applied.shortBreakDuration != latched.shortBreakDuration ||
            isLiveEdited(.longBreakDuration, applied: applied) && applied.longBreakDuration != latched.longBreakDuration ||
            isLiveEdited(.focusesBeforeLongBreak, applied: applied) && applied.focusesBeforeLongBreak != latched.focusesBeforeLongBreak ||
            isLiveEdited(.overtimeEnabled, applied: applied) && applied.overtimeEnabled != latched.overtimeEnabled
    }

    /// True while the just-committed auto-start value differs from the value that was in effect
    /// when the CURRENT segment started — AC-07's "applies at the next boundary" note. `false`
    /// whenever no segment is active. Same self-clearing shape as `hasPendingSegmentRhythmChange`
    /// above (F2): computed against `autoStartInEffectAtSegmentStart`, which `refresh()` re-captures
    /// every time a new segment starts, rather than a flag frozen at commit time.
    var hasPendingAutoStartChange: Bool {
        guard hasActiveSegment, let baseline = autoStartInEffectAtSegmentStart, let applied = lastAppliedSettings else {
            return false
        }
        return applied.autoStartEnabled != baseline
    }

    /// The same question as `hasPendingSegmentRhythmChange` above, but against a CANDIDATE rhythm
    /// that has not yet been committed — the settings window's staged (unsaved) edits (review
    /// round 3, H5/H7). Callers OR this with the committed-based property above, never use it
    /// alone: the committed one keeps reporting a change that is still pending from an EARLIER
    /// commit even after the window is closed and reopened with nothing further edited; this one
    /// adds the preview of an edit made in the CURRENTLY open window, before `commitOnClose` ever
    /// fires. Without it, the note computed only against `lastAppliedSettings` could never appear
    /// while the window was open — `onCommit` fires exactly once, from `commitOnClose()`, so
    /// `lastAppliedSettings` never moves until the window is already closed.
    ///
    /// Gated PER FIELD on `staged.field != applied.field` (a genuine edit to THAT field happened
    /// in THIS window), not on a whole-struct `staged != applied` (review round 4, F2): the
    /// whole-struct gate let ANY field's edit — e.g. auto-start alone — unlock comparing every
    /// OTHER field against `latched`, so a restored-session difference the Engineer never touched
    /// (AC-09's own territory) was reported here too, duplicating that note for a field nobody
    /// staged. Per-field gating also replaces the old blanket `isOneShotOverrideSegment` exclusion
    /// on `focusDuration` (review round 4, F3): during an override, an UNEDITED reopen has
    /// `staged.focusDuration == applied.focusDuration` (both the stored rhythm; the override lives
    /// only in `latched`) so it's excluded for free — but a GENUINE staged edit to Focus during
    /// the override now correctly still raises the note, which the blanket exclusion used to
    /// suppress entirely.
    ///
    /// A field is pending purely on `stagedValue != appliedValue` — a genuine staged edit relative
    /// to what's currently committed — with NO further `stagedValue != latchedValue` exclusion
    /// (review round 5, NEW-3: that second clause is gone). It used to suppress the note whenever
    /// the staged value happened to already equal what the running segment latched — plausible for
    /// an UNEDITED field (where it's redundant with the first clause anyway, since staged == applied
    /// there), but wrong for a genuinely EDITED one: e.g. stored Focus 25 min, a 30-min one-shot
    /// override running (AC-08), the Engineer edits stored Focus to 30 — a real, staged change
    /// (`staged(30) != applied(25)`) that happened to coincide with the override's own latched
    /// length, which the old second clause silently swallowed even though the stored rhythm
    /// genuinely changed and AC-06 promises the note "the change is stated as applying from the
    /// next segment" for any genuine edit, coincidence or not.
    func hasPendingSegmentRhythmChange(against staged: AppSettings) -> Bool {
        guard hasActiveSegment, let applied = lastAppliedSettings else { return false }
        return staged.focusDuration != applied.focusDuration ||
            staged.shortBreakDuration != applied.shortBreakDuration ||
            staged.longBreakDuration != applied.longBreakDuration ||
            staged.focusesBeforeLongBreak != applied.focusesBeforeLongBreak ||
            staged.overtimeEnabled != applied.overtimeEnabled
    }

    /// The same question as `hasPendingAutoStartChange` above, but against a candidate (not yet
    /// committed) auto-start value — the settings window's staged toggle (review round 3, H5/H7).
    /// Same OR-with-the-committed-property contract and same "genuine edit this window" gate as
    /// `hasPendingSegmentRhythmChange(against:)` above.
    func hasPendingAutoStartChange(against stagedAutoStartEnabled: Bool) -> Bool {
        guard hasActiveSegment, let baseline = autoStartInEffectAtSegmentStart,
              let applied = lastAppliedSettings, stagedAutoStartEnabled != applied.autoStartEnabled
        else { return false }
        return stagedAutoStartEnabled != baseline
    }

    /// The most recently forwarded rhythm (i.e. the current stored/committed rhythm) — read by
    /// both pending-note computations above and exposed to the settings UI so its AC-09
    /// "differs from the stored rhythm" comparison always tracks the live committed value instead
    /// of a value snapshotted once at launch (review 2026-08-22, F3). NOT `@ObservationIgnored`:
    /// unlike `engine`, this one IS meant to be read by a view.
    private(set) var lastAppliedSettings: AppSettings?

    /// The auto-start value in effect when the currently active segment began — the baseline
    /// `hasPendingAutoStartChange` compares the latest commit against. `nil` whenever no segment is
    /// active; re-captured by `refresh()` at the instant a new segment starts.
    @ObservationIgnored private var autoStartInEffectAtSegmentStart: Bool?

    /// The rhythm in force when the current segment began — the fixed baseline `isLiveEdited(_:applied:)`
    /// compares the latest commit's OWN value against, field by field. `nil` whenever no segment is
    /// active or none was ever committed before an un-seeded `start()` (see `isLiveEdited`'s own doc
    /// for that fallback). Re-captured at every genuine new-segment boundary (`refresh()`), and
    /// re-captured again by an `isLaunchSeed` commit that arrives WHILE a segment is already active
    /// (a rhythm restored/changed mid-session, AC-09's own scenario) — both are "what's in force now,
    /// before any Engineer edit this segment", never an Engineer edit itself.
    ///
    /// Replaces a per-field `Set<RestoredRhythmField>` that recorded MEMBERSHIP (has this field ever
    /// been live-edited this segment) rather than VALUE (does it still differ from the segment's own
    /// baseline) — review round 6, RD6-A, fixed the note-duplication bug that shape caused, but the
    /// membership itself was insert-only and never revisited: a field edited and then edited BACK to
    /// its baseline value stayed permanently flagged, leaving `hasPendingSegmentRhythmChange` true for
    /// a change that had already netted to zero, while `restoredValuesDiffering` stayed wrongly
    /// excluded for a difference that was never resolved (review round 7, R7-1). Comparing against a
    /// fixed baseline is self-correcting: a round-tripped field's current value equals the baseline
    /// again, so `isLiveEdited` returns `false` for it with no separate "un-edit" bookkeeping.
    @ObservationIgnored private var rhythmAtSegmentStart: AppSettings?

    /// Whether `field`'s value in `applied` genuinely differs from what was in force when the current
    /// segment began (`rhythmAtSegmentStart`) — `hasPendingSegmentRhythmChange`'s and
    /// `restoredValuesDiffering`'s shared per-field gate (review round 7, R7-1).
    ///
    /// `rhythmAtSegmentStart == nil` only when a segment started with NOTHING ever committed first —
    /// a controller used standalone (production always seeds via `wirePersistence` before any `start`,
    /// T14) — and is deliberately never established retroactively: every field counts as edited for
    /// the rest of that segment, matching the old Set's practical effect on this already-defensive-only
    /// path (nothing here claims round-trip precision for a segment that was never given a real
    /// baseline to round-trip against).
    private func isLiveEdited(_ field: RestoredRhythmField, applied: AppSettings) -> Bool {
        guard let baseline = rhythmAtSegmentStart else { return true }
        switch field {
        case .focusDuration: return applied.focusDuration != baseline.focusDuration
        case .shortBreakDuration: return applied.shortBreakDuration != baseline.shortBreakDuration
        case .longBreakDuration: return applied.longBreakDuration != baseline.longBreakDuration
        case .focusesBeforeLongBreak: return applied.focusesBeforeLongBreak != baseline.focusesBeforeLongBreak
        case .overtimeEnabled: return applied.overtimeEnabled != baseline.overtimeEnabled
        }
    }

    /// True for the lifetime of the current segment when it was opened via a one-shot override
    /// (`start(focusDuration:title:)` with a duration differing from the stored rhythm) — AC-08,
    /// not AC-09: a deliberate per-focus choice, not a sign the stored rhythm changed while the app
    /// was closed, so `restoredValuesDiffering` must exclude `.focusDuration` while this is `true`
    /// (review round 2, G3). Reset to `false` on every segment-case change (`refresh()`); set by
    /// `start(focusDuration:title:)` itself, AFTER calling `refresh()`.
    ///
    /// `internal`, not `private` (review round 8, R8-4c): while `hasActiveSegment` is `false`
    /// (i.e. `.idle`), nothing public reads this — `restoredValuesDiffering` and
    /// `hasPendingSegmentRhythmChange` both gate on `hasActiveSegment` first — so a value R7-8's
    /// throw-path guard left dirty after a REJECTED `start` is otherwise unobservable until the
    /// NEXT genuine segment start, which unconditionally re-derives it anyway (`refresh()` resets
    /// it to `false`, then `start`'s own success-path assignment supersedes that). `@testable
    /// import` needs this visibility so a test can assert the value directly, in the narrow window
    /// where the bug actually lives, instead of only through a later segment that would mask it
    /// regardless of whether the guard is present. Mirrors `SessionPersistenceCoordinator`'s
    /// `onDrainBegan` precedent for the same reason.
    @ObservationIgnored var isOneShotOverrideSegment = false

    /// The intent shown for the currently running (or overtime) focus segment — `nil` outside a
    /// focus/overtime state (session-flow, AC-14). Purely a display overlay: `FocusCore` carries no
    /// title for a chained segment (`Transitions.swift` clears `TimerEngine.title` on every chain),
    /// so this tracks `inheritedIntent` instead of the engine's own title.
    ///
    /// **This property is the DISPLAY half only, and it is in-memory.** AC-14's record-level half —
    /// persisting that same intent onto the chained session's own stored row — is
    /// `SessionStoring.updateSessionTitle`, driven by `SessionPersistenceCoordinator`. Corrected
    /// (review round 5, R5-F7): this used to cite sad.md's "modifies zero `FocusCore` types", a
    /// sentence sad.md §5 now explicitly retracts — `SessionStoring` *was* narrowly extended by
    /// exactly that method. Round 4 (R4-F13) fixed the test suite header carrying the same stale
    /// quotation but stopped one file short of this one. View-read — not `@ObservationIgnored`.
    private(set) var displayedIntent: String?

    /// The intent of the current unbroken manual→chained run, or `nil` once the Engineer manually
    /// starts with a blank intent. Set only by `start(focusDuration:title:)`; a chain
    /// (`startNext()` or an engine-internal auto-start boundary) never touches it — that is exactly
    /// what "inherits" means here (AC-14). Survives any number of intervening breaks and is
    /// unaffected by a mid-chain rhythm commit (AC-15) since nothing here reads
    /// `lastAppliedSettings`.
    @ObservationIgnored private var inheritedIntent: String?

    /// Whether the segment currently completing (captured at the top of `refresh()`, before this
    /// flag is possibly reset for the next one) was opened by a MANUAL `start(focusDuration:title:)`
    /// rather than inherited via a chain. `SessionPersistenceCoordinator` reads
    /// `manualIntentToRecord` — never this flag directly — to decide whether a just-completed
    /// focus's name is eligible for the recent-task history (AC-04: only a manual entry bumps
    /// recency; AC-14: inheriting never does).
    @ObservationIgnored private var currentFocusIsManualStart = false

    /// The name to record into recent-task history for the focus session `refresh()` is currently
    /// emitting, or `nil` when nothing is owed — no session emitted, a chained (non-manual) focus
    /// completed, or the manual focus that completed carried no typed name in the first place. Valid
    /// only for the duration of the synchronous `onStateChange` callback this same `refresh()` call
    /// fires (mirrors `session`'s own lifetime). `SessionPersistenceCoordinator` (T7) reads this
    /// inside that callback, alongside `session`, to call `SessionEnrichmentStoring.recordTaskName`.
    @ObservationIgnored private(set) var manualIntentToRecord: String?

    /// The inherited intent to persist onto the JUST-COMPLETED chained session's own stored row, or
    /// `nil` when nothing is owed — no session emitted, the completing focus was itself a MANUAL
    /// start (that path is `manualIntentToRecord`'s territory, mutually exclusive with this one),
    /// or nothing was ever inherited to begin with. Same "valid only for this synchronous callback"
    /// lifetime as `manualIntentToRecord` above (review session-flow round 2, R2-F3: AC-14's
    /// "carries the same intent forward" previously held only for `displayedIntent`'s on-screen
    /// overlay — the persisted record had no title at all for a chained focus, since
    /// `FocusCore.Transitions.openFocus` clears `FocusSession.title` on every chain by design).
    /// `SessionPersistenceCoordinator` reads this to call `SessionStoring.updateSessionTitle` right
    /// after the session's own `recordCompletedFocus` write lands.
    @ObservationIgnored private(set) var inheritedIntentToRecord: String?

    /// Whether a segment is currently active — counting or paused. `.idle` has nothing latched to
    /// compare against (a commit there simply becomes tomorrow's starting point, no note owed);
    /// `.awaitingNext` has no CURRENT segment either (the prior one already completed).
    private var hasActiveSegment: Bool {
        switch state {
        case .focus, .overtime, .breakRunning, .paused: return true
        case .idle, .awaitingNext: return false
        }
    }

    /// Forwards a committed rhythm to the live engine (T9; `SettingsController.onCommit` calls
    /// this via the composition root, T14) — no transition, no emit (`engine.updateSettings`'s
    /// contract): the running segment continues exactly as it started (AC-06), and the completed
    /// record it eventually emits still reflects the values it actually ran on.
    ///
    /// `isLaunchSeed` (review round 2, G2/G3): `true` for the one-time restore of a previously-saved
    /// rhythm into a freshly-created controller (`wirePersistence`, T14) — NOT an Engineer edit. While
    /// a segment is already active, an `isLaunchSeed` commit re-establishes `rhythmAtSegmentStart`
    /// (AC-09's own scenario: the stored rhythm changed/restored mid-session) rather than counting as
    /// a live edit against it (review round 7, R7-1). `false` (the default) is every other caller:
    /// `SettingsController.onCommit`'s real, Engineer-issued commits.
    func applyCommittedSettings(_ settings: AppSettings, isLaunchSeed: Bool = false) {
        engine.updateSettings(settings)
        if hasActiveSegment {
            if autoStartInEffectAtSegmentStart == nil {
                // A segment started before any rhythm was ever committed (a controller used
                // standalone, never seeded via `applyCommittedSettings` before `start` — production
                // always commits at launch first, per `wirePersistence`'s own guarantee). Treat THIS
                // commit as the segment's own baseline retroactively, so it does not spuriously flag
                // itself as "pending" — only a LATER commit that changes auto-start again should.
                autoStartInEffectAtSegmentStart = settings.autoStartEnabled
            }
            if isLaunchSeed {
                rhythmAtSegmentStart = settings
            }
        }
        lastAppliedSettings = settings
    }

    /// Which of a restored/active segment's latched values differ from the current stored rhythm
    /// (T10, AC-09) — a rhythm changed while the session was interrupted lands here. Auto-start is
    /// deliberately never a candidate: it is never frozen into a segment (public-api.md §1.7), so
    /// there is nothing latched to compare it against.
    ///
    /// `.focusDuration` is excluded outright while `isOneShotOverrideSegment` is `true` (review
    /// round 2, G3): a one-shot override (AC-08) deliberately makes the latched focus length differ
    /// from the stored rhythm, and without this exclusion this method reported that deliberate
    /// choice as if the stored rhythm had changed while the app was closed (AC-09) — a claim that
    /// is simply untrue of a live override in the same run.
    ///
    /// Every field is ALSO excluded while `isLiveEdited(_:applied:)` reports it edited this segment
    /// (review round 6, RD6-A — the mirror image of round 5's NEW-2; value-based, review round 7,
    /// R7-1): a field the Engineer genuinely live-edited THIS run, relative to `rhythmAtSegmentStart`,
    /// is AC-06's territory (`hasPendingSegmentRhythmChange`'s note already explains it as "applies
    /// from the next segment"), not AC-09's — nothing was restored. Without this exclusion,
    /// `storedRhythm` (now equal to the just-committed value) diverges from `latched` (the running
    /// segment's frozen-at-entry value) for exactly the field the Engineer just touched, and this
    /// method wrongly reported it as if the app had been reopened onto a rhythm changed while closed.
    /// Gating on VALUE rather than membership is what lets a round-tripped edit (touched, then
    /// committed back to its starting value) fall back OUT of AC-06's territory and INTO this note
    /// again, exactly where a value that never actually changed net belongs (R7-1).
    func restoredValuesDiffering(fromStoredRhythm storedRhythm: AppSettings) -> Set<RestoredRhythmField> {
        guard hasActiveSegment, let applied = lastAppliedSettings else { return [] }
        let latched = snapshot().latched
        var diffs: Set<RestoredRhythmField> = []
        if !isOneShotOverrideSegment, !isLiveEdited(.focusDuration, applied: applied),
           latched.focusDuration != storedRhythm.focusDuration { diffs.insert(.focusDuration) }
        if !isLiveEdited(.shortBreakDuration, applied: applied),
           latched.shortBreakDuration != storedRhythm.shortBreakDuration { diffs.insert(.shortBreakDuration) }
        if !isLiveEdited(.longBreakDuration, applied: applied),
           latched.longBreakDuration != storedRhythm.longBreakDuration { diffs.insert(.longBreakDuration) }
        if !isLiveEdited(.focusesBeforeLongBreak, applied: applied),
           latched.focusesBeforeLongBreak != storedRhythm.focusesBeforeLongBreak { diffs.insert(.focusesBeforeLongBreak) }
        if !isLiveEdited(.overtimeEnabled, applied: applied),
           latched.overtimeEnabled != storedRhythm.overtimeEnabled { diffs.insert(.overtimeEnabled) }
        return diffs
    }

    // MARK: Persistence seam (session-persistence)

    /// A serializable snapshot of the current engine state — the persistence coordinator's write
    /// payload. Read-only passthrough; the controller never persists anything itself.
    func snapshot() -> Snapshot { engine.snapshot() }

    /// Apply a retained snapshot through the engine's `reconcile` — the sole restore/wake-alignment
    /// entry point (AC-09: the engine is the authority; the app never recomputes or overrides).
    @discardableResult func reconcile(_ snapshot: Snapshot) -> FocusSession? {
        let emitted = engine.reconcile(snapshot)
        // Always a new segment: a wake that crossed whole segments while asleep can land on the
        // very case it left (`.focus → … → .focus`), so the case alone cannot prove continuity.
        // Over-counting only lapses a pending finish request; under-counting could finish the
        // wrong segment (global-hotkeys AC-05).
        refresh(emitting: emitted, beginsNewSegment: true)
        return emitted
    }

    /// Reports what `reconcile` would emit for `snapshot` WITHOUT applying it — the live session is
    /// left entirely untouched, no `refresh()` fires. Used by `restore()`'s live-input branch to
    /// recover a retained snapshot's own completed-focus record (AC-04) even when the Engineer's own
    /// action, not this snapshot, is what wins the live session (session-persistence, F127).
    func previewReconcile(_ snapshot: Snapshot) -> FocusSession? {
        engine.previewReconcile(snapshot)
    }

    // MARK: Tick-loop gating

    /// Re-read the engine's state and re-gate the tick loop. Every command funnels through here, so
    /// the loop is (re)started or cancelled exactly when the state crosses the counting boundary.
    /// `emitting` carries any record the triggering command produced, forwarded to the persistence
    /// observer alongside the new state.
    /// Case-only identity of a `TimerState`, ignoring its time payload — lets `tick()` tell "a
    /// counting segment completed and the engine decided what's next" apart from "the same segment
    /// just ticked down another second" or "a focus rolled into overtime" (review round 2, G1).
    private enum SegmentCase: Equatable { case idle, focus, overtime, breakRunning, paused, awaitingNext }

    private func segmentCase(of state: TimerState) -> SegmentCase {
        switch state {
        case .idle: return .idle
        case .focus: return .focus
        case .overtime: return .overtime
        case .breakRunning: return .breakRunning
        case .paused: return .paused
        case .awaitingNext: return .awaitingNext
        }
    }

    /// Whether a `priorCase → newCase` transition is the SAME latched segment continuing, rather
    /// than a new one starting or the current one ending (review round 3, H2/H3). Only two pairs
    /// qualify: `.focus ↔ .overtime` (a focus rolling into overtime latches nothing new — contract
    /// §2.2 reads `overtimeEnabled`, not a fresh settings commit) and pausing/resuming a segment
    /// that stays active (`Paused.segment` — public-api.md's own guarantee — restores the EXACT
    /// prior case, so neither edge latches a new segment either). Narrowed to exclude `.idle` on
    /// either side (review round 4, F13): a bare `.paused ↔ anything` match also covered
    /// `.paused → .idle` (a `cancel()` that genuinely ENDS the segment) and `.idle → .paused` (a
    /// restored-paused snapshot, which is a fresh controller's first case, not a continuation of
    /// anything this instance latched) — no production path reaches either edge today
    /// (`hasActiveSegment` suppresses the notes while idle, and `restore()` only ever runs on a
    /// fresh controller), but the doc below already claimed these were genuine boundaries, which the
    /// unnarrowed code did not actually implement. Every other differing pair (`.focus →
    /// .breakRunning`, `.breakRunning → .focus`, `.overtime → .breakRunning`, entering/leaving
    /// `.idle`/`.awaitingNext`) is a genuine boundary: the previous segment ended and/or a new one
    /// began. Before this helper existed, `refresh()` reset AC-06/AC-09's bookkeeping on ANY case
    /// change, so a pause or an overtime rollover wrongly wiped a live commit's "pending" note and a
    /// one-shot override's exclusion marker, even though the segment they described was still
    /// running.
    private func isContinuationOfSameSegment(_ priorCase: SegmentCase, _ newCase: SegmentCase) -> Bool {
        switch (priorCase, newCase) {
        case (.focus, .overtime), (.overtime, .focus): return true
        case (.paused, let n) where n != .idle: return true
        case (let p, .paused) where p != .idle: return true
        default: return priorCase == newCase
        }
    }

    private func refresh(
        emitting session: FocusSession? = nil, origin explicitOrigin: StateChangeOrigin? = nil,
        consultsAutoStart: Bool = false, beginsNewSegment: Bool = false
    ) {
        // Only `tick()` names an origin; every command takes the scoped one (see `commandOrigin`).
        let origin = explicitOrigin ?? commandOrigin
        let wasActive = hasActiveSegment
        let priorCase = segmentCase(of: state)
        // Captured BEFORE any reset below — this is "was the segment that's completing (if any) a
        // manual start", answering for THIS transition, not whatever the next segment turns out to be.
        let completingFocusWasManualStart = currentFocusIsManualStart
        state = engine.state
        if !wasActive && hasActiveSegment {
            // A new segment just started from rest: whatever is currently committed becomes its
            // baseline, so `hasPendingAutoStartChange` starts this segment clear and only flips once
            // a LATER commit changes auto-start again. Unconditional — this always overwrites
            // whatever `autoStartInEffectAtSegmentStart` held while resting, which is why there is
            // no separate `!hasActiveSegment → nil` reset branch here: `hasPendingAutoStartChange`
            // and its `against:` sibling both gate on `hasActiveSegment` first, so a stale value
            // sitting there while inactive is read by nothing (review round 8, R8-8 — deleted after
            // mutation-proving the whole app-bundle gate stays green with it removed; R7-7's
            // `endingEarlyRestsWithNoPendingAutoStartNote` was pinning this exact unreachable line;
            // strengthened round 9, R9-4, to actually exercise this reset via a subsequent
            // `startNext()` rather than only the trivially-gated inactive state).
            autoStartInEffectAtSegmentStart = lastAppliedSettings?.autoStartEnabled
        } else if consultsAutoStart {
            // Active → active, but through a boundary that genuinely read live `autoStartEnabled`
            // (a focus/break completing via `tick`, or `finishOvertime`) — auto-start's current
            // value has now taken effect for real, so the baseline must catch up here too, not only
            // on inactive→active. Without this, auto-start chaining straight into the next segment
            // left the note claiming a change was still queued after it had already landed (review
            // round 2, G1) — `convertToBreak`/`endFocus` deliberately do NOT pass `consultsAutoStart`
            // (contract §2.2: neither reads the toggle at all), so the note correctly survives them.
            autoStartInEffectAtSegmentStart = lastAppliedSettings?.autoStartEnabled
        }
        // Every genuine NEW segment (a fresh start, a chaining boundary, convert-to-break, ending
        // early, going idle) resets both AC-06/AC-09 bookkeeping — a one-shot override or a live
        // commit is scoped to the ONE segment it happened in, never carried into the next (review
        // round 2, G2/G3). Gated on `isContinuationOfSameSegment` (review round 3, H2/H3), NOT on a
        // bare case difference: `.focus → .overtime` and any `.paused` edge are the SAME segment
        // continuing, and resetting on those wrongly dropped AC-06's note on an overtime rollover and
        // resurrected AC-09's false override note on a pause. `start(focusDuration:title:)` re-sets
        // `isOneShotOverrideSegment` immediately AFTER calling this, so its own override is not wiped
        // out by this reset.
        let newCase = segmentCase(of: state)
        let isCaseBoundary = priorCase != newCase && !isContinuationOfSameSegment(priorCase, newCase)
        // The case boundary suffices for commands and ticks: each crosses at most one boundary
        // per call, so every new segment they begin changes the case. Only `reconcile` can land
        // on the case it left, and it says so through `beginsNewSegment`.
        if beginsNewSegment || isCaseBoundary { segmentGeneration += 1 }
        if isCaseBoundary {
            rhythmAtSegmentStart = lastAppliedSettings
            isOneShotOverrideSegment = false
            // Default: a genuine new focus boundary reached WITHOUT going through
            // `start(focusDuration:title:)` is a chain (`startNext()` or an engine-internal
            // auto-start boundary) — `start` itself overrides this to `true` immediately after
            // calling `refresh()` (same pattern as `isOneShotOverrideSegment` above).
            if newCase == .focus { currentFocusIsManualStart = false }
        }
        // review session-flow round 2, R2-F5: a paused FOCUS (never a paused break, which never had
        // an intent to show) is still the same running segment (`isContinuationOfSameSegment` above
        // already treats `.paused ↔ .focus` as one continuation) — the name must stay visible for
        // "the session's duration" (AC-01), not vanish the instant the Engineer pauses and reappear
        // on resume.
        let isPausedFocus: Bool
        if case .paused(let paused) = state, paused.segment == .focus { isPausedFocus = true } else { isPausedFocus = false }
        displayedIntent = (newCase == .focus || newCase == .overtime || isPausedFocus) ? inheritedIntent : nil
        // AC-04/AC-14: only a MANUALLY-typed name, on a GENUINE completion, is eligible for
        // recent-task history — an inherited (chained) focus's completion must never bump its
        // recency, and a focus ended early (`endFocus()`'s partial record, `actual < planned`) must
        // leave no trace at all, "regardless of what was typed into it" (review session-flow F4:
        // `session != nil` alone was also true of that partial record, so ending early still
        // recorded the typed name).
        let isGenuineCompletion = session.map { $0.actual >= $0.planned } ?? false
        manualIntentToRecord = (isGenuineCompletion && completingFocusWasManualStart) ? inheritedIntent : nil
        inheritedIntentToRecord = (isGenuineCompletion && !completingFocusWasManualStart) ? inheritedIntent : nil
        syncTickLoop()
        onStateChange?(state, session, origin)
    }

    private var isCounting: Bool {
        switch state {
        case .focus, .overtime, .breakRunning: return true
        case .idle, .paused, .awaitingNext: return false
        }
    }

    /// Start the loop on entering a counting state; cancel and release it on leaving one. Idempotent:
    /// staying within counting (e.g. focus→overtime) keeps the same task; leaving retains nothing.
    private func syncTickLoop() {
        if isCounting {
            guard tickTask == nil else { return }
            let interval = tickInterval
            tickTask = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: interval)
                    if Task.isCancelled { break }
                    self?.tick()
                }
            }
        } else {
            tickTask?.cancel()
            tickTask = nil
        }
    }
}

/// The user-facing commands, decoupled from the engine's method names so the popover (T8) can
/// derive its controls from a state and dispatch back through `SessionController.perform`. The
/// valid set per state is the AC-04 table; the engine independently backstops any stray command as
/// a silent no-op (contract §2.1) — this map removes the *offering*, not the safety net.
enum SessionAction: Hashable, CaseIterable {
    case start, pause, resume, endEarly, stop, finishOvertime, convertToBreak, startNext

    static func validActions(for state: TimerState) -> Set<SessionAction> {
        switch state {
        case .idle:          return [.start]
        case .focus:         return [.pause, .endEarly, .stop]
        case .overtime:      return [.finishOvertime, .convertToBreak, .stop]
        case .breakRunning:  return [.pause, .stop]
        case .paused:        return [.resume, .stop]
        case .awaitingNext:  return [.startNext, .stop]
        }
    }
}

/// One of the five values a segment can latch at entry (AC-09) — the candidates
/// `SessionController.restoredValuesDiffering(fromStoredRhythm:)` compares. Auto-start is
/// deliberately absent: it is never latched (public-api.md §1.7).
enum RestoredRhythmField: Hashable, CaseIterable {
    case focusDuration, shortBreakDuration, longBreakDuration, focusesBeforeLongBreak, overtimeEnabled
}

extension AppSettings {
    /// Historically the MVP's ONLY rhythm (spec §1¶3 / sad §4: overtime **on**, auto-start **off**,
    /// 5-min short / 15-min long break, long break every **4** focuses) — corrected (review round
    /// 16, stage-2): the settings-presets feature made all five of these Engineer-editable and
    /// persisted (`SettingsController`/`SettingsStore`), so this is no longer what most launches
    /// actually use. Read today only as `SessionController.start`'s FALLBACK (`base = ... ??
    /// .mvpDefaults(...)`), reached when `lastAppliedSettings` is still `nil` — a state production
    /// never has by the time `start` can be called (T14's `wirePersistence` guarantee seeds it
    /// first) — and by tests that construct a `SessionController` directly, without going through
    /// that seeding. The real values, whenever a rhythm has ever been committed, come from
    /// `SettingsStore` via `SessionPersistenceCoordinator.loadSettingsAtLaunch()`.
    static func mvpDefaults(focusDuration: Duration) -> AppSettings {
        AppSettings(
            focusDuration: focusDuration,
            shortBreakDuration: .seconds(300),
            longBreakDuration: .seconds(900),
            focusesBeforeLongBreak: 4,
            overtimeEnabled: true,
            autoStartEnabled: false
        )
    }
}
