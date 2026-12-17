import Foundation

/// Every string the Today view and the copied worklog share, and the worklog document itself
/// (today-worklog ADR-0006). Pure: a day and a time zone in, text out.
///
/// The output must be byte-identical whatever language or region the Mac is set to (spec AC-09).
/// That is achieved by construction rather than by configuration: this file never asks the system
/// how to write a date or a number. Dates are taken apart into Gregorian components and the
/// digits are assembled by hand, so there is no regional setting that could change the result.
/// `WorklogFormatterTests` scans this very source file for the system formatting APIs and fails
/// if one appears — which is why they are not named here, even in prose.
enum WorklogFormatter {

    static let untitled = "Untitled"
    static let incompleteNote = "today's figures may be incomplete."

    // MARK: Shared strings (the view shows exactly these)

    /// `yyyy-MM-dd` in the Gregorian calendar and the given zone.
    static func dateText(_ date: Date, timeZone: TimeZone) -> String {
        let parts = gregorian(timeZone).dateComponents([.year, .month, .day], from: date)
        return "\(padded(parts.year ?? 0, to: 4))-\(padded(parts.month ?? 0, to: 2))-\(padded(parts.day ?? 0, to: 2))"
    }

    /// `HH:mm`, 24-hour, zero-padded.
    static func timeText(_ date: Date, timeZone: TimeZone) -> String {
        let parts = gregorian(timeZone).dateComponents([.hour, .minute], from: date)
        return "\(padded(parts.hour ?? 0, to: 2)):\(padded(parts.minute ?? 0, to: 2))"
    }

    /// Whole minutes: `25m` below an hour, otherwise `1h 05m`. Hours are never folded into days —
    /// an overtime inflated by a night of sleep is reported as stored, e.g. `26h 00m`.
    static func durationText(minutes: Int) -> String {
        let total = max(0, minutes)
        guard total >= 60 else { return "\(total)m" }
        return "\(total / 60)h \(padded(total % 60, to: 2))m"
    }

    static func overtimeQualifier(countsAsFocus: Bool) -> String {
        countsAsFocus ? "(included in focus time)" : "(not included in focus time)"
    }

    /// Folds every run of white space — line breaks, tabs, non-breaking and Unicode separators
    /// included — into one space, so the text occupies one line. No escaping: this is what the
    /// view shows, as plain text.
    static func singleLine(_ text: String) -> String {
        var result = ""
        result.reserveCapacity(text.count)
        var pendingSpace = false
        for character in text {
            if character.isWhitespace || character.isNewline {
                pendingSpace = true
            } else {
                if pendingSpace { result.append(" ") }
                pendingSpace = false
                result.append(character)
            }
        }
        if pendingSpace { result.append(" ") }
        return result
    }

    // MARK: Markdown

    /// The ten characters that could start or close an inline Markdown construct.
    private static let escapedCharacters: Set<Character> = ["\\", "`", "*", "_", "[", "]", "<", ">", "~", "&"]
    /// A web address containing any of these is not passed through unchanged: they are what a
    /// link with a hidden target, an inline code span or an HTML tag would be built from.
    private static let addressBreakers: Set<Character> = ["\\", "`", "*", "[", "]", "<", ">"]

    /// `singleLine`, then each of the ten characters is preceded by a backslash so the text
    /// renders exactly as typed. A plain web address stays as typed — its underscores, tildes and
    /// ampersands are part of the address, and a bare address cannot hide its target.
    static func escape(_ text: String) -> String {
        singleLine(text)
            .split(separator: " ", omittingEmptySubsequences: false)
            .map { token -> String in
                if isPlainWebAddress(token) { return String(token) }
                var escaped = ""
                escaped.reserveCapacity(token.count)
                for character in token {
                    if escapedCharacters.contains(character) { escaped.append("\\") }
                    escaped.append(character)
                }
                return escaped
            }
            .joined(separator: " ")
    }

    private static func isPlainWebAddress(_ token: Substring) -> Bool {
        guard token.hasPrefix("http://") || token.hasPrefix("https://") else { return false }
        return !token.contains(where: addressBreakers.contains)
    }

    /// The whole worklog. Line feeds only, and exactly one at the end.
    static func markdown(for day: WorklogDay, timeZone: TimeZone) -> String {
        let summary = day.summary
        var rows: [String] = [
            "## Worklog — \(dateText(day.dayStart, timeZone: timeZone))",
            "",
            "- Focus time: \(durationText(minutes: summary.focusMinutes))",
            "- Sessions: \(summary.sessionCount) · Pomodoros: \(summary.pomodoroCount)",
            "- Overtime: \(durationText(minutes: summary.overtimeMinutes)) "
                + overtimeQualifier(countsAsFocus: summary.overtimeCountsAsFocus),
        ]
        if day.isIncomplete {
            rows.append("- Note: \(incompleteNote)")
        }
        rows.append("")
        for line in day.lines {
            rows.append(sessionRow(line, timeZone: timeZone))
        }
        return rows.joined(separator: "\n") + "\n"
    }

    /// User text is always placed after the fixed `- HH:mm · …` prefix, so it never starts a
    /// line — which is why line-start constructs (a heading, a list marker, a quote) need no
    /// escaping of their own.
    private static func sessionRow(_ line: WorklogLine, timeZone: TimeZone) -> String {
        var row = "- \(timeText(line.recordedAt, timeZone: timeZone)) · \(durationText(minutes: line.focusMinutes))"
        if line.overtimeMinutes >= 1 {
            row += " +\(durationText(minutes: line.overtimeMinutes)) overtime"
        }
        row += " — " + (line.title.map(escape) ?? untitled)
        if let note = line.note {
            row += " — " + escape(note)
        }
        return row
    }

    // MARK: Helpers

    private static func gregorian(_ timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    /// ASCII digits, left-padded with zeros. Integer interpolation always yields ASCII digits.
    private static func padded(_ value: Int, to width: Int) -> String {
        let digits = String(value)
        return String(repeating: "0", count: max(0, width - digits.count)) + digits
    }
}
