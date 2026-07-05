import Foundation

/// Cycle position + long-break tally (embedded in `Snapshot`). Together with the latched
/// `focusesBeforeLongBreak`, `position` + `longBreakTally` dictate whether the next break is
/// long or short.
public struct Cycle: Sendable, Equatable, Codable {
    public let currentSegment: SegmentKind
    /// ≥ 0 — counts only focuses that **reached zero**; reset to 0 on long-break start or return
    /// to idle. Not incremented by an early-ended focus (AC-17) or a break.
    public let longBreakTally: Int
    public let position: CyclePosition

    public init(currentSegment: SegmentKind, longBreakTally: Int, position: CyclePosition) {
        self.currentSegment = currentSegment
        self.longBreakTally = longBreakTally
        self.position = position
    }
}

/// Where in the `focus → break → focus …` sequence the cycle is (finding F2, minimal two-phase
/// marker).
public enum CyclePosition: Sendable, Equatable, Codable {
    /// Current/last segment is a focus → next is a break.
    case focusPhase
    /// Current/last segment is a break → next is a focus.
    case breakPhase
}
