import Foundation
import FocusData

/// Shared fixed inputs for the today-worklog tests (T4–T6, and later the view tests). Everything is
/// pinned to one zone and one date so no test reads the machine's clock, zone or region.
enum WorklogFixtures {
    static let timeZone = TimeZone(identifier: "Europe/Berlin")!

    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    /// 2026-12-17 00:00 in Europe/Berlin.
    static let dayStart: Date = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar.date(from: DateComponents(year: 2026, month: 12, day: 17))!
    }()

    /// A wall-clock time on `dayStart`'s date in `timeZone`.
    static func at(hour: Int, minute: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: 17, hour: hour, minute: minute))!
    }

    /// One entry with the durations given in seconds, so tests can state sub-minute values exactly.
    static func entry(
        id: UUID = UUID(),
        recordedAt: Date = at(hour: 10, minute: 0),
        plannedSeconds: Int = 25 * 60,
        actualSeconds: Int = 25 * 60,
        overtimeSeconds: Int = 0,
        title: String? = nil,
        note: String? = nil
    ) -> WorklogEntry {
        WorklogEntry(
            id: id, recordedAt: recordedAt,
            planned: .seconds(plannedSeconds), actual: .seconds(actualSeconds),
            overtime: .seconds(overtimeSeconds), title: title, note: note)
    }

    /// Five sessions mixing an exact, an overtime, an early-ended, a sub-minute-overtime and a
    /// sub-minute session, with awkward text on the last two. Expected figures (setting on):
    /// focus 122 min, 5 sessions, 3 pomodoros, overtime 10 min.
    static var mixedDay: [WorklogEntry] {
        [
            entry(
                id: UUID(uuidString: "00000000-0000-0000-0000-00000000000A")!,
                recordedAt: at(hour: 10, minute: 25),
                plannedSeconds: 25 * 60, actualSeconds: 25 * 60, overtimeSeconds: 0,
                title: "Review PR 482", note: "merged after two fixes"),
            entry(
                id: UUID(uuidString: "00000000-0000-0000-0000-00000000000B")!,
                recordedAt: at(hour: 11, minute: 10),
                plannedSeconds: 25 * 60, actualSeconds: 35 * 60, overtimeSeconds: 10 * 60,
                title: "Draft the migration plan", note: nil),
            entry(
                id: UUID(uuidString: "00000000-0000-0000-0000-00000000000C")!,
                recordedAt: at(hour: 14, minute: 2),
                plannedSeconds: 25 * 60, actualSeconds: 12 * 60, overtimeSeconds: 0,
                title: nil, note: nil),
            entry(
                id: UUID(uuidString: "00000000-0000-0000-0000-00000000000D")!,
                recordedAt: at(hour: 15, minute: 30),
                plannedSeconds: 50 * 60, actualSeconds: 50 * 60 + 20, overtimeSeconds: 20,
                title: "  Deep   work\n block ", note: "   "),
            entry(
                id: UUID(uuidString: "00000000-0000-0000-0000-00000000000E")!,
                recordedAt: at(hour: 16, minute: 0),
                plannedSeconds: 25 * 60, actualSeconds: 20, overtimeSeconds: 0,
                title: "x_y", note: "see https://example.test/a_b?c=1&d=2 *now*"),
        ]
    }

    /// The worklog of `mixedDay` with the overtime setting on and a complete day. Kept as a literal
    /// in source so a grammar change shows up as a visible diff (ADR-0006).
    static let mixedDayMarkdown = """
        ## Worklog — 2026-12-17

        - Focus time: 2h 02m
        - Sessions: 5 · Pomodoros: 3
        - Overtime: 10m (included in focus time)

        - 10:25 · 25m — Review PR 482 — merged after two fixes
        - 11:10 · 25m +10m overtime — Draft the migration plan
        - 14:02 · 12m — Untitled
        - 15:30 · 50m — Deep work block
        - 16:00 · 0m — x\\_y — see <https://example.test/a_b?c=1&d=2> \\*now\\*

        """

    /// Same day, setting off: focus time is the sum of the focus portions (112 min).
    static let mixedDayMarkdownSettingOff = mixedDayMarkdown
        .replacingOccurrences(of: "Focus time: 2h 02m", with: "Focus time: 1h 52m")
        .replacingOccurrences(of: "(included in focus time)", with: "(not included in focus time)")

    /// Same day, setting on, flagged incomplete: one extra line after the Overtime line.
    static let mixedDayMarkdownIncomplete = mixedDayMarkdown
        .replacingOccurrences(
            of: "(included in focus time)\n",
            with: "(included in focus time)\n- Note: today's figures may be incomplete.\n")
}
