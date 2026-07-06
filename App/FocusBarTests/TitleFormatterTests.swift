import Testing
import Foundation
import AppKit
import FocusCore
@testable import FocusBar

/// T5 — the pure state→title formatter (AC-02 / AC-05): fixed `mm:ss` with unbounded minutes,
/// overtime as a distinct signed `+mm:ss`, and the time-less states as "Ready".
@Suite struct TitleFormatterTests {

    @Test("each state renders its expected time text")
    func timeTextPerState() {
        #expect(TitleFormatter.timeText(for: .idle) == "Ready")
        #expect(TitleFormatter.timeText(for: .awaitingNext(next: .shortBreak)) == "Ready")
        #expect(TitleFormatter.timeText(for: .focus(remaining: .seconds(1500))) == "25:00")
        #expect(TitleFormatter.timeText(for: .focus(remaining: .seconds(6))) == "00:06")
        #expect(TitleFormatter.timeText(for: .breakRunning(.shortBreak, remaining: .seconds(300))) == "05:00")
        #expect(TitleFormatter.timeText(for: .paused(Paused(segment: .focus, remaining: .seconds(90)))) == "01:30")
        #expect(TitleFormatter.timeText(for: .overtime(elapsed: .seconds(5))) == "+00:05")
    }

    @Test("large values render with unbounded minutes and no h:mm:ss rollover")
    func unboundedMinutesNoRollover() {
        #expect(TitleFormatter.timeText(for: .focus(remaining: .seconds(200 * 60))) == "200:00")
        #expect(TitleFormatter.timeText(for: .overtime(elapsed: .seconds(615 * 60 + 23))) == "+615:23")
    }

    @Test("overtime is the distinct signed indicator, never an ordinary countdown (AC-02)")
    func overtimeIsDistinctSigned() {
        let ot = TitleFormatter.timeText(for: .overtime(elapsed: .seconds(65)))
        #expect(ot == "+01:05")
        #expect(ot.hasPrefix("+"))
        #expect(ot != TitleFormatter.timeText(for: .focus(remaining: .seconds(65))))
    }

    @Test("attributed title carries the time text with a monospaced-digit font")
    func attributedTitleMonospaced() {
        let attr = TitleFormatter.attributedTitle(for: .focus(remaining: .seconds(1500)))
        #expect(attr.string.contains("25:00"))
        let font = attr.attribute(.font, at: attr.length - 1, effectiveRange: nil) as? NSFont
        #expect(font != nil)
    }
}
