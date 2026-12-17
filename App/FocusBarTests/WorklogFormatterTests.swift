import Testing
import Foundation
import FocusData
@testable import FocusBar

/// T6 — the fixed worklog grammar of ADR-0006 (AC-06, AC-09, AC-13, AC-14). The expected documents
/// are literals in `WorklogFixtures`, so a grammar change is a visible diff.
@Suite struct WorklogFormatterTests {

    private typealias F = WorklogFixtures

    private func mixedDay(on: Bool = true, incomplete: Bool = false) -> WorklogDay {
        WorklogAggregator.day(
            entries: F.mixedDay, dayStart: F.dayStart,
            overtimeCountsAsFocus: on, isIncomplete: incomplete)
    }

    private func utc(_ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    // MARK: snapshots (AC-09, AC-13, AC-14)

    @Test("the mixed day, setting on and complete, matches the snapshot byte for byte")
    func snapshotSettingOn() {
        let text = WorklogFormatter.markdown(for: mixedDay(), timeZone: F.timeZone)
        #expect(text == F.mixedDayMarkdown)
        #expect(Array(text.utf8) == Array(F.mixedDayMarkdown.utf8))
    }

    @Test("setting off changes the focus total and the qualifier, nothing else")
    func snapshotSettingOff() {
        let text = WorklogFormatter.markdown(for: mixedDay(on: false), timeZone: F.timeZone)
        #expect(text == F.mixedDayMarkdownSettingOff)
        #expect(text.contains("- Focus time: 1h 52m\n"))
        #expect(text.contains("- Overtime: 10m (not included in focus time)\n"))
    }

    @Test("an incomplete day carries the note line right after the overtime line")
    func snapshotIncomplete() {
        let text = WorklogFormatter.markdown(for: mixedDay(incomplete: true), timeZone: F.timeZone)
        #expect(text == F.mixedDayMarkdownIncomplete)
        let complete = WorklogFormatter.markdown(for: mixedDay(), timeZone: F.timeZone)
        #expect(!complete.contains("incomplete"))
    }

    @Test("two calls on the same day give identical bytes")
    func repeatable() {
        let day = mixedDay()
        let a = WorklogFormatter.markdown(for: day, timeZone: F.timeZone)
        let b = WorklogFormatter.markdown(for: day, timeZone: F.timeZone)
        #expect(Array(a.utf8) == Array(b.utf8))
    }

    @Test("the document ends with exactly one line feed and has no carriage return")
    func lineEndings() {
        let text = WorklogFormatter.markdown(for: mixedDay(), timeZone: F.timeZone)
        #expect(text.hasSuffix("\n"))
        #expect(!text.hasSuffix("\n\n"))
        #expect(!text.contains("\r"))
    }

    @Test("one session line per session after the summary")
    func oneLinePerSession() {
        let text = WorklogFormatter.markdown(for: mixedDay(), timeZone: F.timeZone)
        // Layout: heading, blank, three summary lines, blank, then the sessions.
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        let secondBlank = lines.indices.filter { lines[$0].isEmpty }.dropFirst().first!
        let sessionLines = lines[(secondBlank + 1)...].filter { $0.hasPrefix("- ") }
        #expect(sessionLines.count == mixedDay().summary.sessionCount)
    }

    @Test("the summary states the overtime qualifier on a day with no overtime too")
    func qualifierWithZeroOvertime() {
        let entries = [F.entry(recordedAt: F.at(hour: 9, minute: 5))]
        for (on, expected) in [
            (true, "- Overtime: 0m (included in focus time)\n"),
            (false, "- Overtime: 0m (not included in focus time)\n"),
        ] {
            let day = WorklogAggregator.day(
                entries: entries, dayStart: F.dayStart, overtimeCountsAsFocus: on, isIncomplete: false)
            #expect(WorklogFormatter.markdown(for: day, timeZone: F.timeZone).contains(expected))
        }
    }

    // MARK: building blocks (AC-06, AC-09)

    @Test("date and time are fixed-format in the zone given, whatever it is")
    func dateAndTimeInThreeZones() {
        let instant = utc(2026, 12, 17, 23, 30)
        #expect(WorklogFormatter.dateText(instant, timeZone: TimeZone(identifier: "UTC")!) == "2026-12-17")
        #expect(WorklogFormatter.timeText(instant, timeZone: TimeZone(identifier: "UTC")!) == "23:30")
        #expect(WorklogFormatter.dateText(instant, timeZone: TimeZone(identifier: "Europe/Berlin")!) == "2026-12-18")
        #expect(WorklogFormatter.timeText(instant, timeZone: TimeZone(identifier: "Europe/Berlin")!) == "00:30")
        #expect(WorklogFormatter.dateText(instant, timeZone: TimeZone(identifier: "America/Los_Angeles")!) == "2026-12-17")
        #expect(WorklogFormatter.timeText(instant, timeZone: TimeZone(identifier: "America/Los_Angeles")!) == "15:30")
    }

    @Test("single-digit month, day, hour and minute are zero-padded; the clock is 24-hour")
    func zeroPadding() {
        let utcZone = TimeZone(identifier: "UTC")!
        let early = utc(2026, 3, 5, 4, 7)
        #expect(WorklogFormatter.dateText(early, timeZone: utcZone) == "2026-03-05")
        #expect(WorklogFormatter.timeText(early, timeZone: utcZone) == "04:07")
        let midnight = utc(2026, 3, 5, 0, 0)
        #expect(WorklogFormatter.timeText(midnight, timeZone: utcZone) == "00:00")
        #expect(WorklogFormatter.timeText(utc(2026, 3, 5, 13, 0), timeZone: utcZone) == "13:00")
    }

    @Test("durations: whole minutes below an hour, then h and two-digit minutes")
    func durationTable() {
        let table: [(Int, String)] = [
            (0, "0m"), (5, "5m"), (25, "25m"), (59, "59m"), (60, "1h 00m"),
            (65, "1h 05m"), (600, "10h 00m"), (1560, "26h 00m"),
        ]
        for (minutes, expected) in table {
            #expect(WorklogFormatter.durationText(minutes: minutes) == expected, "\(minutes)")
        }
    }

    @Test("the overtime qualifier and the incomplete note are the grammar's fixed wording")
    func fixedWording() {
        #expect(WorklogFormatter.overtimeQualifier(countsAsFocus: true) == "(included in focus time)")
        #expect(WorklogFormatter.overtimeQualifier(countsAsFocus: false) == "(not included in focus time)")
        #expect(WorklogFormatter.untitled == "Untitled")
        #expect(WorklogFormatter.incompleteNote == "today's figures may be incomplete.")
    }

    // MARK: locale independence (AC-09)

    /// "Identical under any region setting" is proven structurally: this reads the formatter's own
    /// source and asserts it never names a locale-, calendar- or zone-dependent API. A formatter that
    /// never consults a locale has no locale to vary, which a test that merely ran under three
    /// locales could not show (it would only sample them). The time zone arrives as an argument.
    @Test("the formatter source consults no locale, current calendar or current zone")
    func sourceHasNoLocaleDependence() throws {
        let testFile = URL(fileURLWithPath: #filePath)
        let source = testFile
            .deletingLastPathComponent()   // App/FocusBarTests
            .deletingLastPathComponent()   // App
            .appendingPathComponent("FocusBar/Today/WorklogFormatter.swift")
        let text = try String(contentsOf: source, encoding: .utf8)
        for forbidden in [
            "DateFormatter", "Locale", ".formatted(", "String(format",
            "Calendar.current", "TimeZone.current",
        ] {
            #expect(!text.contains(forbidden), "WorklogFormatter.swift mentions \(forbidden)")
        }
    }
}
