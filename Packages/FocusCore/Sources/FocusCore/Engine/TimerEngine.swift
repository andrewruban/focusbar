import Foundation

/// The timer reducer (contract §2). A value `struct`: the host owns it, calls the `mutating`
/// commands, and re-reads `state` after each. Time comes only from the injected `Clock` — the
/// engine never calls `Date()`. Non-concurrent: the host confines all calls to one actor
/// (contract §4), so there is no internal locking.
public struct TimerEngine {

    /// Current observable state. Reflects the last advancing call's `clock.now`. Starts `.idle`.
    /// Public read; module-internal write (the transition helpers in `Transitions.swift` set it).
    public internal(set) var state: TimerState

    /// The snapshot schema version this engine reads/writes (v1 — exactly one version, no migration).
    public static let currentSchemaVersion: Int = 1

    /// The injected time source. Internal (not private) so the transition helpers in
    /// `Transitions.swift` can read it.
    let clock: any Clock

    /// Live settings, seeded by `start` and replaced by `updateSettings`. `nil` until first set.
    /// The latched-5 apply from the next segment; the live `autoStartEnabled` applies at the next
    /// terminal boundary.
    private(set) var liveSettings: AppSettings?

    /// The current segment's latched settings (embedded into every `snapshot()`). Module-internal
    /// write (re-latched at segment entry by the transition helpers).
    var latched: LatchedSettings

    /// Cycle position + long-break tally. Module-internal write (set by the transition helpers).
    var cycle: Cycle

    /// The current focus title, captured at focus start; immutable for the session (AC-19).
    /// Module-internal write (released by `settleAfterFocus`).
    var title: String?

    /// The wall-clock instant the current state's timing (`remaining`/`elapsed`) was computed.
    /// `tick` advances by `clock.now − anchoredAt`; segment entry re-anchors to `clock.now`. Moves
    /// only forward (`max`), so a backward clock cannot manufacture elapsed time (AC-11).
    /// Module-internal write (advanced by `tick` and re-set at segment entry).
    var anchoredAt: Instant

    public init(clock: any Clock) {
        self.clock = clock
        self.state = .idle
        self.liveSettings = nil
        self.latched = LatchedSettings(
            focusDuration: .zero,
            shortBreakDuration: .zero,
            longBreakDuration: .zero,
            focusesBeforeLongBreak: 0,
            overtimeEnabled: false
        )
        self.cycle = Cycle(currentSegment: .focus, longBreakTally: 0, position: .focusPhase)
        self.title = nil
        self.anchoredAt = clock.now
    }

    /// State-construction initializer used by the restore path (`reconcile`, T11) and by tests to
    /// place the engine in a specific running state. `liveSettings` starts `nil` — a restored engine
    /// has no live `AppSettings` until the host calls `updateSettings` (ADR-0003: reconcile is pure
    /// of `AppSettings`).
    init(
        clock: any Clock,
        state: TimerState,
        latched: LatchedSettings,
        cycle: Cycle,
        title: String?,
        anchoredAt: Instant
    ) {
        self.clock = clock
        self.state = state
        self.liveSettings = nil
        self.latched = latched
        self.cycle = cycle
        self.title = title
        self.anchoredAt = anchoredAt
    }

    // MARK: Settings lifecycle

    /// Deliver a live `AppSettings` change. No transition, no emit — the latched-5 take effect from
    /// the next segment entry; the live `autoStartEnabled` at the next terminal boundary.
    public mutating func updateSettings(_ settings: AppSettings) {
        liveSettings = settings
    }

    // MARK: Commands

    /// Begin a focus segment (AC-01/07/19). Latches the 5 settings, captures the optional title,
    /// enters `.focus`. A silent no-op outside `.idle` (AC-08); throws on a non-positive focus
    /// duration (AC-07).
    public mutating func start(settings: AppSettings, title: String?) throws {
        guard state == .idle else { return }
        guard settings.focusDuration > .zero else { throw TimerError.nonPositiveFocusDuration }

        liveSettings = settings
        latched = makeLatched(from: settings)
        self.title = title
        cycle = Cycle(currentSegment: .focus, longBreakTally: cycle.longBreakTally, position: .focusPhase)
        state = .focus(remaining: settings.focusDuration)
        anchoredAt = clock.now
    }

    /// Advance the running segment by `clock.now` (AC-02/03/11/12). No-op in `.idle`/`.paused`/
    /// `.awaitingNext`. Focus/break count down; overtime counts up. Emits a `FocusSession` only on
    /// an overtime-off focus completion.
    public mutating func tick() -> FocusSession? {
        let elapsed = clampedElapsed(since: anchoredAt)
        anchoredAt = max(anchoredAt, clock.now)   // forward-only: a backward clock cannot rewind it

        switch state {
        case .idle, .paused, .awaitingNext:
            return nil

        case .focus(let remaining):
            let newRemaining = remaining - elapsed
            if newRemaining > .zero {
                state = .focus(remaining: newRemaining)
                return nil
            }
            if latched.overtimeEnabled {
                state = .overtime(elapsed: elapsed - remaining)   // excess past the zero-crossing (≥ 0)
                return nil
            }
            return completeFocusAtZero()

        case .overtime(let accrued):
            state = .overtime(elapsed: accrued + elapsed)
            return nil

        case .breakRunning(let kind, let remaining):
            let newRemaining = remaining - elapsed
            if newRemaining > .zero {
                state = .breakRunning(kind, remaining: newRemaining)
                return nil
            }
            completeBreak()
            return nil
        }
    }

    /// Freeze the running focus/break into `.paused` (AC-06/20). Settles the un-ticked elapsed into
    /// the frozen remaining first, so the freeze reflects the pause instant. A no-op elsewhere —
    /// including overtime (no pause in overtime, spec §8 OQ1).
    public mutating func pause() {
        let elapsed = clampedElapsed(since: anchoredAt)
        switch state {
        case .focus(let remaining):
            state = .paused(Paused(segment: .focus, remaining: max(.zero, remaining - elapsed)))
        case .breakRunning(let kind, let remaining):
            state = .paused(Paused(segment: kind, remaining: max(.zero, remaining - elapsed)))
        default:
            return
        }
        anchoredAt = max(anchoredAt, clock.now)
    }

    /// Restore the exact prior focus/break from `.paused` (AC-06/20) and re-anchor to `clock.now`,
    /// so the paused span is excluded from the countdown. A no-op from any non-paused state (AC-08).
    public mutating func resume() {
        guard case .paused(let paused) = state else { return }
        switch paused.segment {
        case .focus:
            state = .focus(remaining: paused.remaining)
        case .shortBreak, .longBreak:
            state = .breakRunning(paused.segment, remaining: paused.remaining)
        }
        anchoredAt = clock.now
    }

    /// End overtime and record the focus (`actual = planned + overtime`, tally++), resting in
    /// `.awaitingNext` (AC-16). A no-op outside `.overtime`.
    public mutating func finishOvertime() -> FocusSession? {
        guard case .overtime(let accrued) = state else { return nil }
        let session = recordOvertimeFocus(accrued: accrued)
        settleFocusBoundary()
        return session
    }

    /// End overtime, record the focus (as `finishOvertime`, tally++) and open the cycle-dictated
    /// break **immediately**, bypassing `.awaitingNext` even with auto-start off (AC-13). A no-op
    /// outside `.overtime`.
    public mutating func convertToBreak() -> FocusSession? {
        guard case .overtime(let accrued) = state else { return nil }
        let session = recordOvertimeFocus(accrued: accrued)
        openBreak(nextBreakKind())
        return session
    }

    /// End a focus early (AC-17): record a partial (`actual < planned`, `overtime = 0`) **without**
    /// counting the tally, and rest in `.awaitingNext`. Not an auto-start boundary. A no-op outside
    /// `.focus`.
    public mutating func endFocus() -> FocusSession? {
        guard case .focus(let remaining) = state else { return nil }
        let session = recordPartialFocus(remaining: remaining)
        settleAfterFocus()
        return session
    }

    /// Open the cycle-dictated next segment from `.awaitingNext` (AC-04/05/07). The break kind was
    /// decided when the focus completed (stored in `awaitingNext.next`); a focus-open re-applies the
    /// positive-duration guard and, on failure, throws and stays `.awaitingNext`. No-op elsewhere.
    public mutating func startNext() throws {
        guard case .awaitingNext(let next) = state else { return }
        switch next {
        case .focus:
            try openFocus()
        case .shortBreak, .longBreak:
            openBreak(next)
        }
    }

    /// Abandon the current segment (AC-18): back to `.idle`, reset the tally, discard without
    /// recording (distinct from `endFocus`). A no-op when already `.idle`.
    public mutating func cancel() {
        guard state != .idle else { return }
        state = .idle
        cycle = Cycle(currentSegment: .focus, longBreakTally: 0, position: .focusPhase)
        title = nil
    }

    /// Restore state from a snapshot + `clock.now` (AC-10/10b/11/14). A pure total function: it
    /// **never throws**, never re-reads `AppSettings` (uses `snapshot.latched`), and never applies
    /// auto-start chaining. An invalid snapshot resets to `.idle`; a future `capturedAt` is an AC-11
    /// clamp, not a reset. Emits a `FocusSession` only on the overtime-off focus-expiry path.
    public mutating func reconcile(_ snapshot: Snapshot) -> FocusSession? {
        guard isValid(snapshot) else {
            resetToIdle()
            return nil
        }

        latched = snapshot.latched
        cycle = snapshot.cycle
        title = snapshot.title                                     // preserve the focus title across restore (AC-19)
        let elapsed = clampedElapsed(since: snapshot.capturedAt)   // max(0, now − capturedAt), AC-11
        anchoredAt = clock.now

        switch snapshot.state {
        case .idle, .awaitingNext, .paused:
            state = snapshot.state                                 // resting states restore unchanged
            return nil

        case .focus(let remaining):
            let newRemaining = remaining - elapsed
            if newRemaining > .zero {
                state = .focus(remaining: newRemaining)
                return nil
            }
            if snapshot.latched.overtimeEnabled {
                state = .overtime(elapsed: elapsed - remaining)
                return nil
            }
            // Snapshot-deterministic id so re-reconciling the same snapshot emits an identical
            // record — reconcile is a pure total function (§7 determinism, guards N1 duplicates).
            let id = deterministicSessionID(capturedAt: snapshot.capturedAt, planned: snapshot.latched.focusDuration)
            return completeFocusAtZero(id: id, boundary: false)    // emit + tally++, never chains

        case .overtime(let accrued):
            state = .overtime(elapsed: accrued + elapsed)
            return nil

        case .breakRunning(let kind, let remaining):
            let newRemaining = remaining - elapsed
            if newRemaining > .zero {
                state = .breakRunning(kind, remaining: newRemaining)
                return nil
            }
            cycle = Cycle(currentSegment: cycle.currentSegment, longBreakTally: cycle.longBreakTally, position: .breakPhase)
            state = .awaitingNext(next: .focus)                    // break completes; reconcile never chains
            return nil
        }
    }

    /// Reports what `reconcile` WOULD emit for `snapshot`, without applying it to `self` — runs the
    /// real `reconcile` against a scratch copy (a struct copy keeps the same `clock` reference, so
    /// the elapsed-time math is identical) and discards the copy. AC-09 still holds: this is the
    /// engine's own answer, not a re-derivation of it — it is simply never applied to the live state.
    /// Lets a caller recover a retained snapshot's own completed-focus record (AC-04) without
    /// clobbering a live session that has since moved on for an unrelated reason (session-persistence
    /// review round 11, F127).
    public func previewReconcile(_ snapshot: Snapshot) -> FocusSession? {
        var scratch = self
        return scratch.reconcile(snapshot)
    }

    // MARK: Serialization out

    /// Produce a serializable snapshot of the current state, stamping `capturedAt = clock.now`.
    public func snapshot() -> Snapshot {
        Snapshot(
            schemaVersion: Self.currentSchemaVersion,
            state: state,
            latched: latched,
            cycle: cycle,
            capturedAt: clock.now,
            title: title
        )
    }
}
