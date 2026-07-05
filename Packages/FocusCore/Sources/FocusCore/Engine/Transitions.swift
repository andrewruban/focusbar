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
}
