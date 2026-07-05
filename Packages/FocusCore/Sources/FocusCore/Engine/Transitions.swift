import Foundation

/// Pure transition helpers shared by the engine's commands. No I/O beyond reading the injected
/// clock; every function is a deterministic function of its inputs (ADR-0003).
extension TimerEngine {

    /// Embed the **five** latched settings from a live `AppSettings` at segment entry. The
    /// `autoStartEnabled` flag is deliberately excluded — it is read live at each terminal
    /// boundary, never latched.
    func makeLatched(from settings: AppSettings) -> LatchedSettings {
        LatchedSettings(
            focusDuration: settings.focusDuration,
            shortBreakDuration: settings.shortBreakDuration,
            longBreakDuration: settings.longBreakDuration,
            focusesBeforeLongBreak: settings.focusesBeforeLongBreak,
            overtimeEnabled: settings.overtimeEnabled
        )
    }

    /// A snapshot-deterministic `FocusSession.id` for the emit-on-restore path: packing the
    /// snapshot's `capturedAt` and latched `focusDuration` into 16 bytes yields the same id for the
    /// same snapshot, so re-`reconcile`-ing an unsettled focus snapshot cannot fabricate a second,
    /// differently-identified record (§7 determinism / N1).
    func deterministicSessionID(capturedAt: Instant, planned: Duration) -> UUID {
        let words = (capturedAt.timeIntervalSince1970.bitPattern,
                     UInt64(bitPattern: planned.components.seconds))
        return withUnsafeBytes(of: words) { raw in
            UUID(uuid: (raw[0], raw[1], raw[2], raw[3], raw[4], raw[5], raw[6], raw[7],
                        raw[8], raw[9], raw[10], raw[11], raw[12], raw[13], raw[14], raw[15]))
        }
    }

    /// Wall-clock elapsed since `capturedAt`, clamped to zero on a backward clock (AC-11).
    func clampedElapsed(since capturedAt: Instant) -> Duration {
        let delta = clock.now.timeIntervalSince(capturedAt)
        return delta > 0 ? .seconds(delta) : .zero
    }

    /// The cycle-dictated next break: long once the tally has reached the latched threshold,
    /// short otherwise (AC-04). Reads the post-increment tally.
    func nextBreakKind() -> SegmentKind {
        cycle.longBreakTally >= latched.focusesBeforeLongBreak ? .longBreak : .shortBreak
    }

    /// Record a full focus completion at the zero-crossing (overtime off, AC-03/09): emit a
    /// `FocusSession` with `actual = planned`, `overtime = 0`, count the tally, and settle at the
    /// auto-start boundary. Shared by `tick` (T7) and `reconcile`'s overtime-off focus-expiry
    /// restore (T11 passes `boundary: false` — reconcile never chains).
    mutating func completeFocusAtZero(id: UUID = UUID(), boundary: Bool = true) -> FocusSession {
        let session = FocusSession(
            id: id,
            planned: latched.focusDuration,
            actual: latched.focusDuration,
            overtime: .zero,
            title: title
        )
        cycle = Cycle(currentSegment: .focus, longBreakTally: cycle.longBreakTally + 1, position: .focusPhase)
        if boundary {
            settleFocusBoundary()
        } else {
            settleAfterFocus()
        }
        return session
    }

    /// Whether auto-start is live-on (read live at each terminal boundary; never latched).
    var autoStartOn: Bool { liveSettings?.autoStartEnabled ?? false }

    /// Rest after a focus terminal (the auto-start-off / non-boundary path): `.awaitingNext` with
    /// the cycle-dictated next break; the focus title is released. Used by `endFocus` and reconcile.
    mutating func settleAfterFocus() {
        state = .awaitingNext(next: nextBreakKind())
        title = nil
    }

    /// Settle at a focus auto-start *boundary* (tick completion, `finishOvertime`): chain into the
    /// next break if auto-start is live-on, else rest in `.awaitingNext` (AC-15).
    mutating func settleFocusBoundary() {
        if autoStartOn {
            openBreak(nextBreakKind())
        } else {
            settleAfterFocus()
        }
    }

    /// Complete a break (AC-12): no emit. At this auto-start boundary, chain into the next focus if
    /// auto-start is live-on — a non-positive focus duration refuses and rests (no livelock, AC-15).
    mutating func completeBreak() {
        cycle = Cycle(currentSegment: cycle.currentSegment, longBreakTally: cycle.longBreakTally, position: .breakPhase)
        if autoStartOn {
            do {
                try openFocus()
            } catch {
                state = .awaitingNext(next: .focus)
            }
        } else {
            state = .awaitingNext(next: .focus)
        }
    }

    /// The reconcile validity gate (AC-14): the snapshot is honoured only if the schema version is
    /// recognised, every timing duration is non-negative, and the tally is non-negative. A future
    /// `capturedAt` is **not** checked here — that is an AC-11 clamp, not a reset.
    func isValid(_ snapshot: Snapshot) -> Bool {
        guard snapshot.schemaVersion == Self.currentSchemaVersion else { return false }
        guard snapshot.cycle.longBreakTally >= 0 else { return false }

        let stateDurations: [Duration]
        switch snapshot.state {
        case .idle, .awaitingNext:
            stateDurations = []
        case .focus(let remaining), .breakRunning(_, let remaining):
            stateDurations = [remaining]
        case .overtime(let elapsed):
            stateDurations = [elapsed]
        case .paused(let paused):
            stateDurations = [paused.remaining]
        }
        let latchedDurations = [
            snapshot.latched.focusDuration,
            snapshot.latched.shortBreakDuration,
            snapshot.latched.longBreakDuration,
        ]
        return (stateDurations + latchedDurations).allSatisfy { $0 >= .zero }
    }

    /// Reset to `.idle` on an invalid snapshot (AC-14) — no crash, no corrupt restore.
    mutating func resetToIdle() {
        state = .idle
        cycle = Cycle(currentSegment: .focus, longBreakTally: 0, position: .focusPhase)
        title = nil
        anchoredAt = clock.now
    }

    /// Open a focus segment (shared by `startNext` (T10) and the auto-start break→focus chain):
    /// re-latch the 5 from live settings and begin counting. Throws (before any mutation) on a
    /// non-positive — or absent — live focus duration, leaving the state untouched (AC-07).
    mutating func openFocus() throws {
        guard let live = liveSettings, live.focusDuration > .zero else {
            throw TimerError.nonPositiveFocusDuration
        }
        latched = makeLatched(from: live)
        title = nil
        cycle = Cycle(currentSegment: .focus, longBreakTally: cycle.longBreakTally, position: .focusPhase)
        state = .focus(remaining: live.focusDuration)
        anchoredAt = clock.now
    }

    /// Record an overtime terminal (AC-16/13/09): `actual = planned + overtime`, tally++. Settles
    /// the un-ticked overtime elapsed to `clock.now` first.
    mutating func recordOvertimeFocus(accrued: Duration) -> FocusSession {
        let overtime = accrued + clampedElapsed(since: anchoredAt)
        anchoredAt = max(anchoredAt, clock.now)
        let planned = latched.focusDuration
        let session = FocusSession(
            id: UUID(),
            planned: planned,
            actual: planned + overtime,
            overtime: overtime,
            title: title
        )
        cycle = Cycle(currentSegment: .focus, longBreakTally: cycle.longBreakTally + 1, position: .focusPhase)
        return session
    }

    /// Record an early-ended focus (AC-17/09): `actual = planned − remaining` (settled to now),
    /// `overtime = 0`, **no** tally increment.
    mutating func recordPartialFocus(remaining: Duration) -> FocusSession {
        let settledRemaining = max(.zero, remaining - clampedElapsed(since: anchoredAt))
        anchoredAt = max(anchoredAt, clock.now)
        let planned = latched.focusDuration
        return FocusSession(
            id: UUID(),
            planned: planned,
            actual: max(.zero, planned - settledRemaining),
            overtime: .zero,
            title: title
        )
    }

    /// Open a break segment (shared by `convertToBreak` (T9) and `startNext` (T10)): re-latch the 5
    /// from live settings, size the break from the latched duration, reset the tally when opening a
    /// long break (data-model: reset on long-break start), and begin counting.
    mutating func openBreak(_ kind: SegmentKind) {
        if let live = liveSettings {
            latched = makeLatched(from: live)
        }
        let duration = (kind == .longBreak) ? latched.longBreakDuration : latched.shortBreakDuration
        let tally = (kind == .longBreak) ? 0 : cycle.longBreakTally
        cycle = Cycle(currentSegment: kind, longBreakTally: tally, position: .breakPhase)
        state = .breakRunning(kind, remaining: duration)
        title = nil
        anchoredAt = clock.now
    }
}
