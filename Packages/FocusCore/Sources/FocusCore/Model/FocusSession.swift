import Foundation

/// The emitted record — the only value that leaves the engine as a "record". Emitted per
/// completed **focus** only (convert / finish-overtime / complete-at-zero / early-end); break
/// completion emits nothing (AC-12).
///
/// Invariant (AC-09 / §7 KPI): the three durations are three separate, non-negative,
/// non-overlapping values — `actual == planned + overtime` on the overtime path;
/// `actual < planned, overtime == 0` on an early end.
public struct FocusSession: Sendable, Equatable, Codable, Identifiable {
    /// App-generated at focus start (repo ID convention).
    public let id: UUID
    /// The focus duration chosen at start (≥ 0).
    public let planned: Duration
    /// Real focused wall-clock, excluding paused spans (≥ 0).
    public let actual: Duration
    /// Only time accrued strictly after the zero-crossing (≥ 0; 0 when overtime disabled).
    public let overtime: Duration
    /// Optional, opaque, immutable for the session's life (AC-19).
    public let title: String?

    public init(id: UUID, planned: Duration, actual: Duration, overtime: Duration, title: String?) {
        self.id = id
        self.planned = planned
        self.actual = actual
        self.overtime = overtime
        self.title = title
    }
}
