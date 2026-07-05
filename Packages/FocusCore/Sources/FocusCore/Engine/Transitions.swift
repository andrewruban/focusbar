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
    /// `FocusSession` with `actual = planned`, `overtime = 0`, count the tally, and settle. Shared
    /// by `tick` (T7) and `reconcile`'s overtime-off focus-expiry restore (T11).
    mutating func completeFocusAtZero() -> FocusSession {
        let session = FocusSession(
            id: UUID(),
            planned: latched.focusDuration,
            actual: latched.focusDuration,
            overtime: .zero,
            title: title
        )
        cycle = Cycle(currentSegment: .focus, longBreakTally: cycle.longBreakTally + 1, position: .focusPhase)
        settleAfterFocus()
        return session
    }

    /// Settle after a focus terminal — the auto-start-off path (T10 adds the auto-start-on chain).
    /// Rests in `.awaitingNext` with the cycle-dictated next break; the focus title is released.
    mutating func settleAfterFocus() {
        state = .awaitingNext(next: nextBreakKind())
        title = nil
    }

    /// Complete a break (AC-12): no emit, rest awaiting the next focus.
    mutating func completeBreak() {
        cycle = Cycle(currentSegment: cycle.currentSegment, longBreakTally: cycle.longBreakTally, position: .breakPhase)
        state = .awaitingNext(next: .focus)
    }
}
