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
    /// Only these two cases exist: a controlled `reconcile` is filtered out earlier by the
    /// coordinator's `isApplyingControlledReconcile` flag, so it never reaches an origin check.
    enum StateChangeOrigin {
        /// An Engineer-issued command — every `SessionController` method except `tick()`.
        case command
        /// The tick loop firing. Advances state truthfully, but nobody asked it to.
        case timer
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
    /// throws (AC-07) and the caught error leaves the state unchanged.
    func start(focusDuration: Duration, title: String?) {
        let base = lastAppliedSettings ?? .mvpDefaults(focusDuration: focusDuration)
        let settings = AppSettings(
            focusDuration: focusDuration,
            shortBreakDuration: base.shortBreakDuration,
            longBreakDuration: base.longBreakDuration,
            focusesBeforeLongBreak: base.focusesBeforeLongBreak,
            overtimeEnabled: base.overtimeEnabled,
            autoStartEnabled: base.autoStartEnabled
        )
        try? engine.start(settings: settings, title: title)
        refresh()
    }

    func pause() { engine.pause(); refresh() }
    func resume() { engine.resume(); refresh() }
    func startNext() { try? engine.startNext(); refresh() }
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

    /// The one timer-driven entry point — `origin: .timer`, so the persistence coordinator does not
    /// mistake a tick for Engineer input (F112). Every other command defaults to `.command`.
    @discardableResult func tick() -> FocusSession? { let e = engine.tick(); refresh(emitting: e, origin: .timer); return e }
    @discardableResult func endFocus() -> FocusSession? { let e = engine.endFocus(); refresh(emitting: e); return e }
    @discardableResult func finishOvertime() -> FocusSession? { let e = engine.finishOvertime(); refresh(emitting: e); return e }
    @discardableResult func convertToBreak() -> FocusSession? { let e = engine.convertToBreak(); refresh(emitting: e); return e }

    // MARK: Settings forwarding (T9, AC-06/AC-07)

    /// True while the running segment's latched values (duration/threshold/overtime) differ from
    /// what was last committed — AC-06's "applies from the next segment" note shows only while
    /// this is true. `false` whenever no segment is active.
    private(set) var hasPendingSegmentRhythmChange = false

    /// True while the just-committed auto-start value differs from what was previously in effect
    /// during an active segment — AC-07's "applies at the next boundary" note, worded distinctly
    /// from the segment-rhythm one above. `false` whenever no segment is active.
    private(set) var hasPendingAutoStartChange = false

    /// The most recently forwarded rhythm, so a later commit can tell whether auto-start actually
    /// flipped — the engine never exposes its own live auto-start value back (it is deliberately
    /// not part of `Snapshot`/`LatchedSettings`, AC-07/public-api.md §1.7), so this controller is
    /// the only place that can know.
    @ObservationIgnored private var lastAppliedSettings: AppSettings?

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
    func applyCommittedSettings(_ settings: AppSettings) {
        engine.updateSettings(settings)

        guard hasActiveSegment else {
            hasPendingSegmentRhythmChange = false
            hasPendingAutoStartChange = false
            lastAppliedSettings = settings
            return
        }

        let latched = snapshot().latched
        hasPendingSegmentRhythmChange =
            settings.focusDuration != latched.focusDuration ||
            settings.shortBreakDuration != latched.shortBreakDuration ||
            settings.longBreakDuration != latched.longBreakDuration ||
            settings.focusesBeforeLongBreak != latched.focusesBeforeLongBreak ||
            settings.overtimeEnabled != latched.overtimeEnabled

        if let previous = lastAppliedSettings {
            hasPendingAutoStartChange = settings.autoStartEnabled != previous.autoStartEnabled
        } else {
            hasPendingAutoStartChange = false
        }
        lastAppliedSettings = settings
    }

    /// Which of a restored/active segment's latched values differ from the current stored rhythm
    /// (T10, AC-09) — a rhythm changed while the session was interrupted lands here. Auto-start is
    /// deliberately never a candidate: it is never frozen into a segment (public-api.md §1.7), so
    /// there is nothing latched to compare it against.
    func restoredValuesDiffering(fromStoredRhythm storedRhythm: AppSettings) -> Set<RestoredRhythmField> {
        guard hasActiveSegment else { return [] }
        let latched = snapshot().latched
        var diffs: Set<RestoredRhythmField> = []
        if latched.focusDuration != storedRhythm.focusDuration { diffs.insert(.focusDuration) }
        if latched.shortBreakDuration != storedRhythm.shortBreakDuration { diffs.insert(.shortBreakDuration) }
        if latched.longBreakDuration != storedRhythm.longBreakDuration { diffs.insert(.longBreakDuration) }
        if latched.focusesBeforeLongBreak != storedRhythm.focusesBeforeLongBreak { diffs.insert(.focusesBeforeLongBreak) }
        if latched.overtimeEnabled != storedRhythm.overtimeEnabled { diffs.insert(.overtimeEnabled) }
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
        refresh(emitting: emitted)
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
    private func refresh(emitting session: FocusSession? = nil, origin: StateChangeOrigin = .command) {
        state = engine.state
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
    /// The five non-focus settings are fixed in the MVP (spec §1¶3 / sad §4): overtime **on**,
    /// auto-start **off**, 5-min short / 15-min long break, long break every **4** focuses. Only the
    /// focus duration is user-chosen (the picker, T7). Settings editing/persistence is a later feature.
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
