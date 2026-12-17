import Foundation

/// The overtime-as-focus preference (today-worklog ADR-0004). A port of its own rather than two
/// more requirements on `SessionEnrichmentStoring`: that protocol has many conformers that have
/// nothing to do with the worklog, and it has no default implementations to hide behind.
public protocol WorklogPreferenceStoring: Sendable {
    /// `true` when overtime counts towards the focus-time total. A store that has never saved the
    /// preference reads as `true` (spec AC-14).
    func loadOvertimeCountsAsFocus() async throws -> Bool

    /// Upserts the single preference row. Never creates a second one.
    func saveOvertimeCountsAsFocus(_ value: Bool) async throws
}
