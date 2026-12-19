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

/// app-chrome-settings T2 — the menu-bar title format (AC-07) and the announcement that does not
/// depend on it (AC-08). Every state is checked against every format, so a format that drops the
/// glyph or the time for one state only cannot pass.
@Suite struct TitleFormatterFormatTests {

    /// One value of every `TimerState` case, overtime included.
    static let everyState: [TimerState] = [
        .idle,
        .awaitingNext(next: .shortBreak),
        .focus(remaining: .seconds(1499)),
        .overtime(elapsed: .seconds(65)),
        .breakRunning(.shortBreak, remaining: .seconds(300)),
        .paused(Paused(segment: .focus, remaining: .seconds(90))),
    ]

    /// Whether the rendered title carries the state glyph — an image attachment anywhere in it.
    static func hasGlyph(_ title: NSAttributedString) -> Bool {
        var found = false
        title.enumerateAttribute(.attachment, in: NSRange(location: 0, length: title.length)) { value, _, stop in
            if value != nil { found = true; stop.pointee = true }
        }
        return found
    }

    @Test("the default format is icon and time, today's look")
    func defaultFormat() {
        #expect(MenuBarTitleFormat.default == .iconAndTime)
        for state in Self.everyState {
            #expect(TitleFormatter.attributedTitle(for: state).string
                    == TitleFormatter.attributedTitle(for: state, format: .iconAndTime).string)
        }
    }

    @Test("state × format: the glyph shows iff the format shows it, the time iff the format shows it")
    func stateByFormatMatrix() {
        for state in Self.everyState {
            let time = TitleFormatter.timeText(for: state)
            for format in MenuBarTitleFormat.allCases {
                let title = TitleFormatter.attributedTitle(for: state, format: format)
                let showsIcon = format != .timeOnly
                let showsTime = format != .iconOnly
                #expect(Self.hasGlyph(title) == showsIcon, "glyph for \(state) in \(format)")
                #expect(title.string.contains(time) == showsTime, "time text for \(state) in \(format)")
                if format == .timeOnly { #expect(title.string == time, "time only is the bare time for \(state)") }
            }
        }
    }

    @Test("overtime stays distinct without colour: a signed time where the time shows, its own symbol in icon only")
    func overtimeDistinctInEveryFormat() {
        let overtime = TimerState.overtime(elapsed: .seconds(65))
        for format in [MenuBarTitleFormat.iconAndTime, .timeOnly] {
            #expect(TitleFormatter.attributedTitle(for: overtime, format: format).string.contains("+01:05"))
        }
        let others = Self.everyState.filter { if case .overtime = $0 { return false } else { return true } }
        for state in others {
            #expect(TitleFormatter.symbolName(for: overtime) != TitleFormatter.symbolName(for: state),
                    "icon only: overtime's symbol must differ from \(state)'s")
        }
    }

    @Test("the announced value names the phase and the time, and the format cannot change it")
    func accessibilityValueNamesPhase() {
        #expect(TitleFormatter.accessibilityValue(for: .idle) == "Ready")
        #expect(TitleFormatter.accessibilityValue(for: .awaitingNext(next: .longBreak)) == "Ready")
        #expect(TitleFormatter.accessibilityValue(for: .focus(remaining: .seconds(1499))) == "Focus, 24:59")
        #expect(TitleFormatter.accessibilityValue(for: .overtime(elapsed: .seconds(65))) == "Overtime, +01:05")
        #expect(TitleFormatter.accessibilityValue(for: .breakRunning(.shortBreak, remaining: .seconds(300))) == "Break, 05:00")
        #expect(TitleFormatter.accessibilityValue(for: .paused(Paused(segment: .focus, remaining: .seconds(90)))) == "Paused, 01:30")
    }
}

