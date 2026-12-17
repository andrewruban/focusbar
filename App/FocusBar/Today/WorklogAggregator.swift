import Foundation
import FocusData

/// Turns the day's stored entries into the figures and lines the Engineer sees (today-worklog
/// ADR-0005). Pure: no store, no clock, no view — everything it needs is an argument.
///
/// Two kinds of number, kept apart on purpose (spec §8, rounding):
/// - **Counts** are decided on exact stored durations. A session that ran 24 m 40 s of a planned
///   25 m is shown as 25 minutes and is still not a pomodoro.
/// - **Displayed durations** are whole minutes, and every total is the sum of the values shown on
///   the lines — so a total can differ from the exact stored sum by up to half a minute per value,
///   and in exchange the worklog always adds up.
enum WorklogAggregator {

    static func day(
        entries: [WorklogEntry],
        dayStart: Date,
        overtimeCountsAsFocus: Bool,
        isIncomplete: Bool
    ) -> WorklogDay {
        // The store already returns oldest first; sorting here keeps the order a property of this
        // function rather than of its caller. The sort is stable, so equal times keep input order.
        let ordered = entries.sorted { $0.recordedAt < $1.recordedAt }

        var lines: [WorklogLine] = []
        lines.reserveCapacity(ordered.count)
        var pomodoroCount = 0
        var exactFocusPortion = Duration.zero
        var exactOvertime = Duration.zero

        for entry in ordered {
            // On the overtime path the store guarantees actual == planned + overtime, and on an
            // early end overtime is zero — so this is the planned length or the shorter actual.
            let focusPortion = entry.actual - entry.overtime
            exactFocusPortion += focusPortion
            exactOvertime += entry.overtime
            if entry.actual >= entry.planned { pomodoroCount += 1 }

            lines.append(WorklogLine(
                id: entry.id,
                recordedAt: entry.recordedAt,
                focusMinutes: wholeMinutes(focusPortion),
                overtimeMinutes: wholeMinutes(entry.overtime),
                title: cleaned(entry.title),
                note: cleaned(entry.note)
            ))
        }

        let focusPortionMinutes = lines.reduce(0) { $0 + $1.focusMinutes }
        let overtimeMinutes = lines.reduce(0) { $0 + $1.overtimeMinutes }

        // The setting changes one figure only. The overtime total, the counts and every line are
        // identical either way, which is what makes switching it back restore the earlier total
        // exactly (spec AC-15).
        let summary = WorklogSummary(
            focusMinutes: focusPortionMinutes + (overtimeCountsAsFocus ? overtimeMinutes : 0),
            sessionCount: lines.count,
            pomodoroCount: pomodoroCount,
            overtimeMinutes: overtimeMinutes,
            overtimeCountsAsFocus: overtimeCountsAsFocus,
            exactFocus: exactFocusPortion + (overtimeCountsAsFocus ? exactOvertime : .zero),
            exactOvertime: exactOvertime
        )
        return WorklogDay(dayStart: dayStart, summary: summary, lines: lines, isIncomplete: isIncomplete)
    }

    /// Nearest whole minute, a half minute rounding up: 29.9 s is 0, 30 s is 1, 90 s is 2.
    /// Stored durations are never negative; a negative input is clamped to zero rather than
    /// rounded towards a negative minute count.
    static func wholeMinutes(_ duration: Duration) -> Int {
        let seconds = Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
        guard seconds > 0 else { return 0 }
        return Int((seconds / 60 + 0.5).rounded(.down))
    }

    /// Blank space around the text is not shown, and text made only of blank space counts as
    /// missing (spec AC-07). Inner white space is left alone here — folding it to single spaces
    /// is the formatter's job, because that is a rule about one-line output, not about meaning.
    private static func cleaned(_ text: String?) -> String? {
        guard let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }
}
