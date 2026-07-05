import Foundation

/// The timer reducer (contract §2). A value `struct`: the host owns it, calls the `mutating`
/// commands, and re-reads `state` after each. Time comes only from the injected `Clock` — the
/// engine never calls `Date()`. Non-concurrent: the host confines all calls to one actor
/// (contract §4), so there is no internal locking.
public struct TimerEngine {

    /// Current observable state. Reflects the last advancing call's `clock.now`. Starts `.idle`.
    public private(set) var state: TimerState

    /// The snapshot schema version this engine reads/writes (v1 — exactly one version, no migration).
    public static let currentSchemaVersion: Int = 1

    /// The injected time source. Internal (not private) so the transition helpers in
    /// `Transitions.swift` can read it.
    let clock: any Clock

    /// Live settings, seeded by `start` and replaced by `updateSettings`. `nil` until first set.
    /// The latched-5 apply from the next segment; the live `autoStartEnabled` applies at the next
    /// terminal boundary.
    private(set) var liveSettings: AppSettings?

    /// The current segment's latched settings (embedded into every `snapshot()`).
    private(set) var latched: LatchedSettings

    /// Cycle position + long-break tally.
    private(set) var cycle: Cycle

    /// The current focus title, captured at focus start; immutable for the session (AC-19).
    private(set) var title: String?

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
    }

    /// Abandon the current segment (AC-18): back to `.idle`, reset the tally, discard without
    /// recording (distinct from `endFocus`). A no-op when already `.idle`.
    public mutating func cancel() {
        guard state != .idle else { return }
        state = .idle
        cycle = Cycle(currentSegment: .focus, longBreakTally: 0, position: .focusPhase)
        title = nil
    }

    // MARK: Serialization out

    /// Produce a serializable snapshot of the current state, stamping `capturedAt = clock.now`.
    public func snapshot() -> Snapshot {
        Snapshot(
            schemaVersion: Self.currentSchemaVersion,
            state: state,
            latched: latched,
            cycle: cycle,
            capturedAt: clock.now
        )
    }
}
