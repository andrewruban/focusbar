import Foundation

/// One session as the Today view and the worklog show it: whole-minute values and cleaned text.
struct WorklogLine: Equatable, Sendable, Identifiable {
    let id: UUID
    /// When the record was written — the time on the line and the sort key.
    let recordedAt: Date
    /// The focus portion (the session's duration without its overtime), in whole minutes. Always
    /// shown, as zero if need be: a session is never dropped for being short (spec AC-07).
    let focusMinutes: Int
    /// Overtime in whole minutes. Zero means the line shows no overtime at all.
    let overtimeMinutes: Int
    /// Trimmed focus intent; `nil` when missing or made only of blank space.
    let title: String?
    /// Trimmed post-session note; `nil` when missing or made only of blank space.
    let note: String?
}

/// The day's figures. The minute values are sums of the values shown on the lines, so the
/// worklog always adds up; the `exact…` values are the same figures before rounding, kept so the
/// aggregation can be checked against the stored durations (spec §6, aggregation row).
struct WorklogSummary: Equatable, Sendable {
    let focusMinutes: Int
    let sessionCount: Int
    let pomodoroCount: Int
    let overtimeMinutes: Int
    /// Which way the overtime-as-focus setting stood when the figures were computed. Carried here
    /// because the summary always says so, on a day without overtime as well (spec AC-14).
    let overtimeCountsAsFocus: Bool
    let exactFocus: Duration
    let exactOvertime: Duration
}

/// Everything the Today view renders and the worklog prints for one day.
struct WorklogDay: Equatable, Sendable {
    let dayStart: Date
    let summary: WorklogSummary
    /// Oldest first.
    let lines: [WorklogLine]
    /// True when the record of the day is known to be missing something (spec AC-13).
    let isIncomplete: Bool

    var isEmpty: Bool { lines.isEmpty }
}
