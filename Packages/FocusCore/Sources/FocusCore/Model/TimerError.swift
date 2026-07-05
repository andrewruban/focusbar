/// The only typed error (ADR-0005). Illegal transitions are **silent no-ops** (no error); the
/// only typed error is invalid input — a non-positive focus duration at any focus entry
/// (`start` or `startNext`).
public enum TimerError: Error, Sendable, Equatable {
    case nonPositiveFocusDuration
}
