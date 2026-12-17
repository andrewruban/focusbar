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
    ///
    /// Works on Unicode scalars, like everything else here that decides what a character is.
    /// Unicode joins some characters to their neighbours into one `Character` — a "prepend"
    /// character such as U+0600 takes the space after it, a space takes a combining mark after it —
    /// and a `Character` is judged by its first scalar only. Folding by `Character` therefore left
    /// the first kind of space unfolded and dropped the mark of the second
    /// (review round 2 of 2026-12-17; `WorklogEscapingTests.singleLineFoldsPerScalar`).
    static func singleLine(_ text: String) -> String {
        var result = String.UnicodeScalarView()
        var pendingSpace = false
        for scalar in text.unicodeScalars {
            if scalar.properties.isWhitespace {
                pendingSpace = true
            } else {
                if pendingSpace { result.append(" ") }
                pendingSpace = false
                result.append(scalar)
            }
        }
        if pendingSpace { result.append(" ") }
        return String(result)
    }

    // MARK: Markdown

    /// The ten characters that could start or close an inline Markdown construct.
    private static let escapedScalars: Set<Unicode.Scalar> = ["\\", "`", "*", "_", "[", "]", "<", ">", "~", "&"]
    /// A web address containing any of these is not written as a link: they are what a link with
    /// a hidden target, an inline code span or an HTML tag would be built from, and the last two
    /// would end the link early.
    private static let addressBreakers: Set<Unicode.Scalar> = ["\\", "`", "*", "[", "]", "<", ">"]
    /// Sentence punctuation that ends a token is written after the link, not inside it, so
    /// "see https://a.test/x." links to the address and not to the address plus a full stop.
    private static let trailingPunctuation: Set<Unicode.Scalar> = [".", ",", ";", ":", "!", "?"]

    /// `singleLine`, then each of the ten characters is preceded by a backslash so the text
    /// renders exactly as typed (spec AC-11). A plain web address is written as a link instead —
    /// see `autolink(_:)`.
    ///
    /// The text is split into words at the single spaces `singleLine` left, scalar by scalar — so
    /// a word, and with it an address, can never contain white space.
    static func escape(_ text: String) -> String {
        var escaped = String.UnicodeScalarView()
        let words = Array(singleLine(text).unicodeScalars).split(separator: " ", omittingEmptySubsequences: false)
        for (index, word) in words.enumerated() {
            if index > 0 { escaped.append(" ") }
            escaped.append(contentsOf: autolink(word) ?? escapedText(word))
        }
        return String(escaped)
    }

    /// Walks Unicode scalars, not `Character`s. Swift joins `*` with a following variation
    /// selector, joiner or combining mark into one `Character`, which is not equal to `"*"`, so a
    /// per-`Character` check let the keycap emoji `*️⃣` and `*` + an invisible joiner through
    /// unescaped — and a Markdown renderer reads the scalar, not Swift's grouping (review of
    /// 2026-12-17; `WorklogEscapingTests.escapesPerScalar`).
    private static func escapedText(_ word: ArraySlice<Unicode.Scalar>) -> [Unicode.Scalar] {
        var escaped: [Unicode.Scalar] = []
        escaped.reserveCapacity(word.count)
        for scalar in word {
            if escapedScalars.contains(scalar) { escaped.append("\\") }
            escaped.append(scalar)
        }
        return escaped
    }

    /// `<address>` for a word that is a plain web address, `nil` for anything else.
    ///
    /// The angle-bracket form is used rather than the bare address because only it reads as typed
    /// in every CommonMark renderer: inside it no emphasis and no backslash is read, so the underscores, tildes and
    /// ampersands of an address need no backslash (which would corrupt the address wherever the
    /// text is pasted as plain text) and cannot become emphasis — a bare
    /// `…/blob/main/__init__.py` renders "init" in bold where bare addresses are not linked. The
    /// link's target is its visible text, so it cannot hide where it leads.
    private static func autolink(_ word: ArraySlice<Unicode.Scalar>) -> [Unicode.Scalar]? {
        let scalars = Array(word)
        guard isPlainWebAddress(scalars) else { return nil }
        var end = scalars.count
        while end > 0, trailingPunctuation.contains(scalars[end - 1]) { end -= 1 }
        return ["<"] + scalars[..<end] + [">"] + scalars[end...]
    }

    /// Starts with `http://` or `https://`, and holds nothing that would end the link early, be
    /// interpreted inside it, or make it not a link at all: none of `addressBreakers`, no control
    /// character, no white space, and nothing shaped like a character reference (`&copy;`,
    /// `&#42;`) — a renderer decodes those even inside a link, so the text would not read as typed.
    /// `escape` never hands this a word with white space in it; the check is here so that the
    /// rule "no space inside the brackets" does not rest on how the caller split the text.
    private static func isPlainWebAddress(_ scalars: [Unicode.Scalar]) -> Bool {
        guard scalars.starts(with: "http://".unicodeScalars) || scalars.starts(with: "https://".unicodeScalars) else {
            return false
        }
        for (index, scalar) in scalars.enumerated() {
            if addressBreakers.contains(scalar) || scalar.properties.generalCategory == .control { return false }
            if scalar.properties.isWhitespace { return false }
            if scalar == "&", startsCharacterReference(scalars[(index + 1)...]) { return false }
        }
        return true
    }

    /// Whether the scalars after an `&` complete a character reference: a name of ASCII letters
    /// and digits, or `#` and decimal digits, or `#x` and hexadecimal digits — then `;`.
    private static func startsCharacterReference(_ rest: ArraySlice<Unicode.Scalar>) -> Bool {
        var body = rest
        let isAllowed: (Unicode.Scalar) -> Bool
        if body.first == "#" {
            body = body.dropFirst()
            if body.first == "x" || body.first == "X" {
                body = body.dropFirst()
                isAllowed = { $0.isASCII && $0.properties.isASCIIHexDigit }
            } else {
                isAllowed = { ("0"..."9").contains($0) }
            }
        } else {
            isAllowed = { $0.isASCII && ($0.properties.isAlphabetic || ("0"..."9").contains($0)) }
        }
        let name = body.prefix(while: isAllowed)
        return !name.isEmpty && body.dropFirst(name.count).first == ";"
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
