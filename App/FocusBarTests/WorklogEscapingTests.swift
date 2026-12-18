import Testing
import Foundation
import FocusData
@testable import FocusBar

/// T6 — escaping of typed text (AC-11, ADR-0006): ten characters escaped with one backslash, every
/// run of white space folded to one space (escaping is per Unicode scalar), and plain web addresses
/// written as CommonMark autolinks.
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

    @Test("a plain http or https address is written as an autolink, underscore, tilde and ampersand included")
    func plainAddresses() {
        for url in ["http://a.test/x_y", "https://a.test/~me?a=1&b=2", "https://a.test/a_b_c"] {
            #expect(WorklogFormatter.escape(url) == "<\(url)>")
        }
        #expect(WorklogFormatter.escape("https://github.com/o/r/blob/main/__init__.py")
            == "<https://github.com/o/r/blob/main/__init__.py>")
        #expect(WorklogFormatter.escape("https://x.test/~user") == "<https://x.test/~user>")
    }

    @Test("an address between ordinary words becomes an autolink; the words around it are escaped")
    func addressMidSentence() {
        #expect(WorklogFormatter.escape("see_this https://a.test/a_b~c&d now_ok")
            == "see\\_this <https://a.test/a_b~c&d> now\\_ok")
        #expect(WorklogFormatter.escape("see https://example.test/a_b?c=1&d=2 now")
            == "see <https://example.test/a_b?c=1&d=2> now")
    }

    @Test("trailing sentence punctuation is written after the closing bracket", arguments: [
        ("read https://x.test/a.", "read <https://x.test/a>."),
        ("https://x.test/a,", "<https://x.test/a>,"),
        ("https://x.test/a;", "<https://x.test/a>;"),
        ("https://x.test/a:", "<https://x.test/a>:"),
        ("https://x.test/a!", "<https://x.test/a>!"),
        ("https://x.test/a?", "<https://x.test/a>?"),
        ("https://x.test/a?!", "<https://x.test/a>?!"),
        ("https://x.test/a.,;:!?", "<https://x.test/a>.,;:!?"),
    ])
    func trailingPunctuation(input: String, expected: String) {
        #expect(WorklogFormatter.escape(input) == expected)
    }

    @Test("punctuation inside an address, not trailing, stays inside the autolink")
    func innerPunctuationStays() {
        #expect(WorklogFormatter.escape("https://x.test/a?b=1") == "<https://x.test/a?b=1>")
        #expect(WorklogFormatter.escape("https://x.test/a.b,c;d:e!f") == "<https://x.test/a.b,c;d:e!f>")
    }

    @Test("a token that is not a plain address is escaped as text, never wrapped", arguments: [
        ("https://x.test/a&copy;b", "https://x.test/a\\&copy;b"),
        ("https://x.test/a&#42;b", "https://x.test/a\\&#42;b"),
        ("https://x.test/a&#x2A;b", "https://x.test/a\\&#x2A;b"),
        ("https://x.test/[a](b)", "https://x.test/\\[a\\](b)"),
        ("https://x.test/<b>", "https://x.test/\\<b\\>"),
        ("https://x.test/a\u{7}b", "https://x.test/a\u{7}b"),
        ("https://x.test/*\u{FE0F}", "https://x.test/\\*\u{FE0F}"),
    ])
    func notPlainAddress(input: String, expected: String) {
        let escaped = WorklogFormatter.escape(input)
        #expect(Array(escaped.unicodeScalars) == Array(expected.unicodeScalars))
        #expect(!escaped.hasPrefix("<"))
    }

    /// Review round 2. Unicode joins a "prepend" character (U+0600 here) with the space after it
    /// into one `Character`, whose first scalar is not white space. Folding and splitting by
    /// `Character` therefore left that space inside the token — inside the angle brackets, where a
    /// space makes the link not a link, so the brackets showed and the text after it was parsed.
    @Test("a space joined to the character before it still ends the address and still separates words")
    func spaceJoinedToAPrependCharacter() {
        let escaped = WorklogFormatter.escape("https://a.test/x\u{0600} _y_ ~~z~~")
        let expected = "<https://a.test/x\u{0600}> \\_y\\_ \\~\\~z\\~\\~"
        #expect(Array(escaped.unicodeScalars) == Array(expected.unicodeScalars))
    }

    @Test("no white-space scalar ever lies between the angle brackets of an address", arguments: [
        "https://a.test/x\u{0600} y", "https://a.test/x\u{0600}\ty", "https://a.test/x\u{0600}\u{00A0}y",
        "https://a.test/x\u{0600}\u{2028}y", "https://a.test/x\u{110BD} y",
    ])
    func noWhiteSpaceInsideAnAddress(input: String) throws {
        let scalars = Array(WorklogFormatter.escape(input).unicodeScalars)
        let open = try #require(scalars.firstIndex(of: "<"))
        let close = try #require(scalars.firstIndex(of: ">"))
        #expect(!scalars[open...close].contains { $0.properties.isWhitespace })
        #expect(scalars.filter { $0.properties.isWhitespace } == [" "], "every white-space run is one plain space")
    }

    @Test("folding white space works on scalars: a run is one space whatever precedes it, and a mark after a space is kept")
    func singleLineFoldsPerScalar() {
        // The space directly after U+0600 is the one Unicode joins to it; the tab and space that
        // follow are an ordinary run. Folding by `Character` left two spaces here.
        #expect(Array(WorklogFormatter.singleLine("a\u{0600} \t b").unicodeScalars) == Array("a\u{0600} b".unicodeScalars))
        #expect(Array(WorklogFormatter.singleLine("a \u{301}b").unicodeScalars) == Array("a \u{301}b".unicodeScalars))
        #expect(Array(WorklogFormatter.singleLine("a\r\n\u{0600} b").unicodeScalars) == Array("a \u{0600} b".unicodeScalars))
    }

    @Test("an ampersand that is not a character reference does not disqualify the address")
    func bareAmpersandIsFine() {
        #expect(WorklogFormatter.escape("https://x.test/a?b=1&c=2;d") == "<https://x.test/a?b=1&c=2;d>")
    }

    @Test("a Markdown link is escaped whole, so no link forms")
    func markdownLink() {
        #expect(WorklogFormatter.escape("[text](https://evil.test)") == "\\[text\\](https://evil.test)")
    }

    @Test("an upper-case scheme is not an address and is escaped normally")
    func upperCaseScheme() {
        #expect(WorklogFormatter.escape("HTTPS://a.test/a_b") == "HTTPS://a.test/a\\_b")
    }

    // MARK: per Unicode scalar (ADR-0006)

    /// Each case joins a Markdown character to a following combining or joining scalar. Compared
    /// as scalar arrays so a grapheme-cluster-level implementation cannot pass by coincidence.
    @Test("a Markdown scalar followed by a combining or joining scalar is still escaped", arguments: [
        ("*\u{FE0F}\u{20E3}urgent*\u{FE0F}\u{20E3}", "\\*\u{FE0F}\u{20E3}urgent\\*\u{FE0F}\u{20E3}"),
        ("`\u{200D}x`\u{200D}", "\\`\u{200D}x\\`\u{200D}"),
        ("_\u{301}a_\u{301}", "\\_\u{301}a\\_\u{301}"),
        ("~\u{200D}~\u{200D}x~\u{200D}~\u{200D}", "\\~\u{200D}\\~\u{200D}x\\~\u{200D}\\~\u{200D}"),
        ("[\u{200D}x]\u{200D}(https://evil.test)", "\\[\u{200D}x\\]\u{200D}(https://evil.test)"),
    ])
    func escapesPerScalar(input: String, expected: String) {
        #expect(Array(WorklogFormatter.escape(input).unicodeScalars) == Array(expected.unicodeScalars))
    }

    private static let escapedScalars: Set<Unicode.Scalar> = ["\\", "`", "*", "_", "[", "]", "<", ">", "~", "&"]

    /// Reads the output back: a backslash must introduce a set scalar (the inserted escape), and
    /// every other scalar must not be in the set. Dropping the inserted backslashes must give
    /// back the single-lined input.
    @Test("every scalar of the set in the output is preceded by an inserted backslash", arguments: [
        "plain", "a*b_c", "*\u{FE0F}\u{20E3}x", "\\\\", "`\u{200D}`\u{301}", "~\u{200D}[\u{200D}]&\u{301}<\u{200D}>",
        "line\n*two*", "\\*", "x&y\u{301}",
    ])
    func everySetScalarIsEscaped(input: String) {
        let output = Array(WorklogFormatter.escape(input).unicodeScalars)
        var decoded = String.UnicodeScalarView()
        var index = 0
        while index < output.count {
            let scalar = output[index]
            if scalar == "\\" {
                #expect(index + 1 < output.count, "dangling backslash")
                guard index + 1 < output.count else { break }
                #expect(Self.escapedScalars.contains(output[index + 1]), "backslash before a non-set scalar")
                decoded.append(output[index + 1])
                index += 2
            } else {
                #expect(!Self.escapedScalars.contains(scalar), "unescaped \(scalar.escaped(asASCII: true))")
                decoded.append(scalar)
                index += 1
            }
        }
        #expect(String(decoded) == WorklogFormatter.singleLine(input))
    }

    // MARK: display text is not Markdown

    @Test("the Today view's line texts carry neither backslashes nor autolink brackets, the Markdown does")
    func displayTextVersusMarkdown() {
        let entry = F.entry(title: "x_y", note: "see https://example.test/a_b?c=1&d=2 *now*")
        let day = WorklogAggregator.day(
            entries: [entry], dayStart: F.dayStart, overtimeCountsAsFocus: true, isIncomplete: false)
        let texts = TodayView.lineTexts(for: day.lines[0], timeZone: F.timeZone)
        #expect(texts.note == "see https://example.test/a_b?c=1&d=2 *now*")
        #expect(texts.title == "x_y")
        let markdown = WorklogFormatter.markdown(for: day, timeZone: F.timeZone)
        #expect(markdown.contains("x\\_y — see <https://example.test/a_b?c=1&d=2> \\*now\\*"))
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
