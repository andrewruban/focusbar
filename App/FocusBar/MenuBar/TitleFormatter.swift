import Foundation
import AppKit
import FocusCore

/// Pure `TimerState → menu-bar title` formatter (AC-02 / AC-05). The time logic is AppKit-free and
/// fully unit-testable via `timeText(for:)`; `attributedTitle(for:format:)` wraps it with monospaced
/// digits (no width jitter, spec §6.1) and a per-state SF Symbol glyph, in the format the Engineer
/// chose (app-chrome-settings AC-07). The imperative binding to the `NSStatusItem` title lives in
/// `MenuBarController.syncTitle`.
///
/// What assistive technology announces is `accessibilityValue(for:)`, which takes no format at all:
/// the format changes what is drawn, never what is announced (app-chrome-settings AC-08). Making
/// that a missing parameter rather than a rule to remember is the point.
enum TitleFormatter {

    /// The bare title text for a state: fixed `mm:ss` with **unbounded minutes** for a countdown,
    /// a distinct **signed** `+mm:ss` counting up for overtime, and `"Ready"` for the time-less
    /// states. Never rolls over to `h:mm:ss`.
    static func timeText(for state: TimerState) -> String {
        switch state {
        case .idle, .awaitingNext:
            return "Ready"
        case .focus(let remaining), .breakRunning(_, let remaining):
            return clock(remaining)
        case .paused(let paused):
            return clock(paused.remaining)
        case .overtime(let elapsed):
            return "+" + clock(elapsed)
        }
    }

    /// What assistive technology announces for the menu-bar item: the phase word and the time
    /// ("Focus, 24:59", "Overtime, +01:05"), or "Ready" alone when no time runs. Before
    /// app-chrome-settings it announced the time alone, which said nothing about the phase once
    /// time only made focus, break and paused look alike (AC-08). A function of the state alone —
    /// see the type's doc.
    static func accessibilityValue(for state: TimerState) -> String {
        let phase: String
        switch state {
        case .idle, .awaitingNext: return "Ready"
        case .focus:               phase = "Focus"
        case .overtime:            phase = "Overtime"
        case .breakRunning:        phase = "Break"
        case .paused:              phase = "Paused"
        }
        return "\(phase), \(timeText(for: state))"
    }

    /// The rendered status-item title in `format`, all in a monospaced-digit system font so the
    /// width never jitters as digits change:
    /// - `.iconAndTime` — the per-state glyph, a space, then the time text (today's look);
    /// - `.timeOnly` — the time text alone;
    /// - `.iconOnly` — the glyph alone. Overtime stays distinct without colour here through its own
    ///   glyph, as the signed time does in the other two (AC-08).
    ///
    /// If the system cannot supply the glyph, the time text is drawn whatever the format: an icon
    /// only item with neither would be an empty, unclickable-looking slot in the menu bar.
    static func attributedTitle(for state: TimerState, format: MenuBarTitleFormat = .default) -> NSAttributedString {
        let font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        let result = NSMutableAttributedString()

        let glyph = format == .timeOnly
            ? nil
            : NSImage(systemSymbolName: symbolName(for: state), accessibilityDescription: nil)
        if let glyph {
            let attachment = NSTextAttachment()
            attachment.image = glyph
            result.append(NSAttributedString(attachment: attachment))
        }

        if format != .iconOnly || glyph == nil {
            if glyph != nil { result.append(NSAttributedString(string: " ")) }
            result.append(NSAttributedString(string: timeText(for: state)))
        }
        result.addAttribute(.font, value: font, range: NSRange(location: 0, length: result.length))
        return result
    }

    /// `mm:ss` from a non-negative duration, minutes unbounded (≥ 2 digits), seconds zero-padded.
    private static func clock(_ duration: Duration) -> String {
        let total = max(0, Int(duration.components.seconds))
        return String(format: "%02d:%02d", total / 60, total % 60)
    }

    /// Per-state SF Symbol glyph (spec §1¶3 "per-state glyph"). Where the time shows, overtime's
    /// distinctness is carried by the signed `+` text and the glyph reinforces the phase; in icon
    /// only the glyph is all there is, so overtime's must differ from every other state's
    /// (app-chrome-settings AC-08 — `TitleFormatterFormatTests` checks it). Internal for that test.
    static func symbolName(for state: TimerState) -> String {
        switch state {
        case .idle, .awaitingNext: return "hourglass"
        case .focus:               return "timer"
        case .overtime:            return "flame"
        case .breakRunning:        return "cup.and.saucer"
        case .paused:              return "pause.circle"
        }
    }
}
