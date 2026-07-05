import Foundation

/// Input value consumed (not owned) by the engine. The engine reads six fields and **latches
/// five** at segment entry; editing / validating / persisting `AppSettings` is out of scope
/// (a separate settings module owns it).
public struct AppSettings: Sendable, Equatable, Codable {
    /// > 0 enforced at the engine's command boundary (AC-07); latched.
    public let focusDuration: Duration
    /// Trusted upstream; latched.
    public let shortBreakDuration: Duration
    /// Trusted upstream; latched.
    public let longBreakDuration: Duration
    /// The long-break threshold; trusted upstream; latched.
    public let focusesBeforeLongBreak: Int
    /// Latched.
    public let overtimeEnabled: Bool
    /// **Not latched** — read live at each terminal boundary (AC-10b/AC-15).
    public let autoStartEnabled: Bool

    public init(
        focusDuration: Duration,
        shortBreakDuration: Duration,
        longBreakDuration: Duration,
        focusesBeforeLongBreak: Int,
        overtimeEnabled: Bool,
        autoStartEnabled: Bool
    ) {
        self.focusDuration = focusDuration
        self.shortBreakDuration = shortBreakDuration
        self.longBreakDuration = longBreakDuration
        self.focusesBeforeLongBreak = focusesBeforeLongBreak
        self.overtimeEnabled = overtimeEnabled
        self.autoStartEnabled = autoStartEnabled
    }
}

/// The five settings latched at segment entry (embedded in `Snapshot`). Read once at segment
/// entry, held for the whole segment — a mid-segment `AppSettings` change takes effect only from
/// the next segment. The `autoStartEnabled` flag is deliberately absent (read live, never
/// latched), so `reconcile` never consults it.
public struct LatchedSettings: Sendable, Equatable, Codable {
    /// > 0 (guarded at the command boundary — AC-07).
    public let focusDuration: Duration
    /// Trusted upstream (no validation here).
    public let shortBreakDuration: Duration
    /// Trusted upstream.
    public let longBreakDuration: Duration
    /// The long-break threshold; trusted upstream.
    public let focusesBeforeLongBreak: Int
    /// Read once at segment entry, held for the segment.
    public let overtimeEnabled: Bool

    public init(
        focusDuration: Duration,
        shortBreakDuration: Duration,
        longBreakDuration: Duration,
        focusesBeforeLongBreak: Int,
        overtimeEnabled: Bool
    ) {
        self.focusDuration = focusDuration
        self.shortBreakDuration = shortBreakDuration
        self.longBreakDuration = longBreakDuration
        self.focusesBeforeLongBreak = focusesBeforeLongBreak
        self.overtimeEnabled = overtimeEnabled
    }
}
