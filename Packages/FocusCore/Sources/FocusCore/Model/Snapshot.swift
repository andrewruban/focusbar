import Foundation

/// The `Clock` port's wall-clock instant — must survive sleep/relaunch, so it is a wall-clock
/// `Date`, never a monotonic clock. Defined here because `Snapshot.capturedAt` (T3) needs it
/// before `Ports/Clock.swift` (T4); the `Clock` protocol consumes this same alias.
public typealias Instant = Date

/// The serializable restore value, owned by the engine (ADR-0004). Input/output of
/// `reconcile(snapshot, clock.now)` — a pure total function (ADR-0003). Embeds `latched` so
/// `reconcile` is pure of `AppSettings`, and `cycle` so restore sequences the next break.
public struct Snapshot: Sendable, Equatable, Codable {
    /// == `TimerEngine.currentSchemaVersion` (1) — the validity-gate field (AC-14).
    public let schemaVersion: Int
    public let state: TimerState
    public let latched: LatchedSettings
    public let cycle: Cycle
    /// The wall-clock instant the snapshot was taken. `reconcile` computes
    /// `elapsed = clock.now − capturedAt` (clamped ≥ 0, AC-11); a `capturedAt` later than `now`
    /// is an AC-11 clamp, **not** a reset (N1 > future-timestamp reset).
    public let capturedAt: Instant
    /// The running focus's title (AC-19). Embedded so a focus completed by `reconcile`
    /// (overtime-off past its deadline) emits a `FocusSession` carrying the title, and a restored
    /// running focus keeps it for its eventual record. `nil` for non-focus / untitled states.
    public let title: String?

    public init(
        schemaVersion: Int,
        state: TimerState,
        latched: LatchedSettings,
        cycle: Cycle,
        capturedAt: Instant,
        title: String? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.state = state
        self.latched = latched
        self.cycle = cycle
        self.capturedAt = capturedAt
        self.title = title
    }
}
