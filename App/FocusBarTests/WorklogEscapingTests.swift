import Testing
import Foundation
import FocusData
@testable import FocusBar

/// T6 — escaping of typed text (AC-11, ADR-0006): ten characters escaped with one backslash, every
/// run of white space folded to one space, and plain web addresses left as typed.
@Suite struct WorklogEscapingTests {

    private typealias F = WorklogFixtures

    // MARK: the ten characters

    @Test("each escaped character is preceded by exactly one backslash", arguments: [
        ("\\", "\\\\"), ("`", "\\`"), ("*", "\\*"), ("_", "\\_"), ("[", "\\["),
        ("]", "\\]"), ("<", "\\<"), (">", "\\>"), ("~", "\\~"), ("&", "\\&"),
    ])
    func eachCharacter(input: String, expected: String) {
        #expect(WorklogFormatter.escape(input) == expected)
        #expect(WorklogFormatter.escape("a\(input)b") == "a\(expected)b")
    }

    @Test("all ten together")
    func allTen() {
        #expect(WorklogFormatter.escape("\\`*_[]<>~&") == "\\\\\\`\\*\\_\\[\\]\\<\\>\\~\\&")
    }

    @Test("characters outside the set are left alone")
    func othersStay() {
        let text = "# - + . ! | ( ) : \" ' = { } , ; ? / % $ @ ^"
        #expect(WorklogFormatter.escape(text) == text)
    }

    // MARK: white space

    @Test("every white-space form folds to one space", arguments: [
        "a\nb", "a\r\nb", "a\rb", "a\tb", "a\u{2028}b", "a\u{2029}b", "a\u{00A0}b",
        "a   b", "a \n \r\n\t b",
    ])
    func whiteSpaceFolds(input: String) {
        #expect(WorklogFormatter.singleLine(input) == "a b")
        #expect(WorklogFormatter.escape(input) == "a b")
    }

    @Test("singleLine folds but does not escape")
    func singleLineDoesNotEscape() {
        #expect(WorklogFormatter.singleLine("x_y *z*\n[a]") == "x_y *z* [a]")
        #expect(WorklogFormatter.escape("x_y *z*\n[a]") == "x\\_y \\*z\\* \\[a\\]")
    }

    // MARK: web addresses

    @Test("a plain http or https address is written as typed, underscore, tilde and ampersand included")
    func plainAddresses() {
        for url in ["http://a.test/x_y", "https://a.test/~me?a=1&b=2", "https://a.test/a_b_c"] {
            #expect(WorklogFormatter.escape(url) == url)
        }
    }

    @Test("an address between ordinary words stays; the words around it are escaped")
    func addressMidSentence() {
        #expect(WorklogFormatter.escape("see_this https://a.test/a_b~c&d now_ok")
            == "see\\_this https://a.test/a_b~c&d now\\_ok")
    }

    @Test("an address with a forbidden character is escaped like any text", arguments: [
        ("https://a.test/[x]", "https://a.test/\\[x\\]"),
        ("https://a.test/<b>", "https://a.test/\\<b\\>"),
        ("https://a.test/*x", "https://a.test/\\*x"),
        ("https://a.test/`x`", "https://a.test/\\`x\\`"),
        ("https://a.test/a\\b", "https://a.test/a\\\\b"),
        ("http://a.test/x_[y]", "http://a.test/x\\_\\[y\\]"),
    ])
    func disguisedAddress(input: String, expected: String) {
        #expect(WorklogFormatter.escape(input) == expected)
    }

    @Test("a Markdown link is escaped whole, so no link forms")
    func markdownLink() {
        #expect(WorklogFormatter.escape("[text](https://evil.test)") == "\\[text\\](https://evil.test)")
    }

    @Test("an upper-case scheme is not an address and is escaped normally")
    func upperCaseScheme() {
        #expect(WorklogFormatter.escape("HTTPS://a.test/a_b") == "HTTPS://a.test/a\\_b")
    }

    // MARK: structure cannot be typed in (AC-11)

    private static let injections = [
        "# Heading", "- item", "| a | b |", "```", "> quote", "1. one", "line1\nline2",
    ]

    private func document(title: String?, note: String?) -> [String] {
        var entries = F.mixedDay
        let c = entries[2]
        entries[2] = WorklogEntry(
            id: c.id, recordedAt: c.recordedAt, planned: c.planned, actual: c.actual,
            overtime: c.overtime, title: title, note: note)
        let day = WorklogAggregator.day(
            entries: entries, dayStart: F.dayStart, overtimeCountsAsFocus: true, isIncomplete: false)
        let text = WorklogFormatter.markdown(for: day, timeZone: F.timeZone)
        return text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    }

    @Test("typed structure stays on its session's line and changes no other line", arguments: injections)
    func injectionAsTitleAndNote(input: String) {
        let neutral = document(title: "Neutral", note: "neutral")
        for hostile in [
            document(title: input, note: nil),
            document(title: "Neutral", note: input),
            document(title: input, note: input),
        ] {
            #expect(hostile.count == neutral.count)
            let index = neutral.firstIndex { $0.hasPrefix("- 14:02") }!
            #expect(hostile[index].hasPrefix("- 14:02 · 12m — "))
            for i in neutral.indices where i != index {
                #expect(hostile[i] == neutral[i], "line \(i) changed")
            }
        }
    }
}
