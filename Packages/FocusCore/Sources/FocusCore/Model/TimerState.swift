import Foundation

/// The observable timer state. Timing lives on the state itself (contract D2 / ADR-0002):
/// the host switches on the case and reads the payload each `tick` — the engine holds no timer.
public enum TimerState: Sendable, Equatable, Codable {
    /// Nothing running.
    case idle
    /// A focus segment counting **down** toward zero.
    case focus(remaining: Duration)
    /// Past the zero-crossing, counting **up** — overtime has no deadline (ADR-0002), so it
    /// carries `elapsed`, never `remaining`.
    case overtime(elapsed: Duration)
    /// A short or long break counting **down**.
    case breakRunning(SegmentKind, remaining: Duration)
    /// Frozen; the payload is time-invariant (never decays while paused).
    case paused(Paused)
    /// Resting between segments; `startNext` opens `next`.
    case awaitingNext(next: SegmentKind)
}

/// The unit of latching — a break's long/short-ness is intrinsic to the segment.
public enum SegmentKind: Sendable, Equatable, Codable {
    case focus
    case shortBreak
    case longBreak
}

/// The frozen payload of a paused segment: what was paused, and the remaining time at the
/// pause instant. `segment` lets `resume` restore the exact prior case (AC-06/AC-20) and lets a
/// paused snapshot restore time-invariantly (AC-10b).
public struct Paused: Sendable, Equatable, Codable {
    public let segment: SegmentKind
    public let remaining: Duration

    public init(segment: SegmentKind, remaining: Duration) {
        self.segment = segment
        self.remaining = remaining
    }
}
