import SwiftUI

/// What the popover's controls say about the global shortcuts (global-hotkeys AC-06): a control
/// that a shortcut stands for names that shortcut's combination in its help text and accessibility
/// hint — only while the shortcut is on and FocusBar holds it.
///
/// Closures rather than the controller itself, so the mapping is tested without one; built from the
/// live `GlobalShortcutController` and `ShortcutLabels` by `init(shortcuts:labels:)`, whose closures
/// read observable state — called inside a view body, they make the view follow the switch, a
/// refused claim and an input-source change.
struct ShortcutHints {
    let isActive: @MainActor (GlobalShortcut) -> Bool
    let combination: @MainActor (GlobalShortcut) -> String

    init(isActive: @escaping @MainActor (GlobalShortcut) -> Bool,
         combination: @escaping @MainActor (GlobalShortcut) -> String) {
        self.isActive = isActive
        self.combination = combination
    }

    @MainActor
    init(shortcuts: GlobalShortcutController, labels: ShortcutLabels) {
        self.init(isActive: { shortcuts.isActive($0) }, combination: { labels.combination(for: $0) })
    }

    /// The shortcut a popover control stands for: Start (for the stored length), Pause, Resume and
    /// Start Next for start/pause; End Early and Finish for finish. Stop and Convert to Break have
    /// none — no shortcut does them (ADR-0002).
    static func shortcut(for action: SessionAction) -> GlobalShortcut? {
        switch action {
        case .start, .pause, .resume, .startNext: return .startPause
        case .endEarly, .finishOvertime: return .finish
        case .stop, .convertToBreak: return nil
        }
    }

    @MainActor
    func hint(for action: SessionAction) -> String? {
        guard let shortcut = Self.shortcut(for: action), isActive(shortcut) else { return nil }
        let combination = combination(shortcut)
        return shortcut == .finish ? "Global shortcut: \(combination), pressed twice" : "Global shortcut: \(combination)"
    }
}

extension View {
    /// Applies `hint` as both the help text and the accessibility hint, or nothing when `nil`.
    @ViewBuilder
    func shortcutHint(_ hint: String?) -> some View {
        if let hint {
            help(hint).accessibilityHint(hint)
        } else {
            self
        }
    }
}
