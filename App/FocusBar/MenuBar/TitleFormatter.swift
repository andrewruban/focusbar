import Foundation
import AppKit
import FocusCore

/// Pure `TimerState → menu-bar title` formatter (AC-02 / AC-05). The time logic is AppKit-free and
/// fully unit-testable via `timeText(for:)`; `attributedTitle(for:)` wraps it with monospaced digits
/// (no width jitter, spec §6.1) and a per-state SF Symbol glyph. The imperative binding to the
/// `NSStatusItem` title lives in T6.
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

    /// The rendered status-item title: a per-state SF Symbol glyph, a space, then the time text,
    /// all in a monospaced-digit system font so the width never jitters as digits change.
    static func attributedTitle(for state: TimerState) -> NSAttributedString {
        let font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        let result = NSMutableAttributedString()

        if let glyph = NSImage(systemSymbolName: symbolName(for: state), accessibilityDescription: nil) {
            let attachment = NSTextAttachment()
            attachment.image = glyph
            result.append(NSAttributedString(attachment: attachment))
            result.append(NSAttributedString(string: " "))
        }

        result.append(NSAttributedString(string: timeText(for: state)))
        result.addAttribute(.font, value: font, range: NSRange(location: 0, length: result.length))
        return result
    }

    /// `mm:ss` from a non-negative duration, minutes unbounded (≥ 2 digits), seconds zero-padded.
    private static func clock(_ duration: Duration) -> String {
        let total = max(0, Int(duration.components.seconds))
        return String(format: "%02d:%02d", total / 60, total % 60)
    }

    /// Per-state SF Symbol glyph (spec §1¶3 "per-state glyph"). Overtime's distinctness is carried
    /// by the signed `+` text; the glyph reinforces the phase.
    private static func symbolName(for state: TimerState) -> String {
        switch state {
        case .idle, .awaitingNext: return "hourglass"
        case .focus:               return "timer"
        case .overtime:            return "flame"
        case .breakRunning:        return "cup.and.saucer"
        case .paused:              return "pause.circle"
        }
    }
}
