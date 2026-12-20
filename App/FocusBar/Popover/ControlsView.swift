import SwiftUI
import FocusCore

/// Renders exactly the state-valid controls (AC-04) and wires each button to its `SessionController`
/// command. It never re-derives validity — the truth is `SessionAction.validActions` (T4); this view
/// only turns that set into a stably-ordered list of buttons.
struct ControlsView: View {

    let controller: SessionController
    /// The global shortcuts' hints (global-hotkeys AC-06); `nil` names none.
    var shortcutHints: ShortcutHints? = nil

    var body: some View {
        VStack(spacing: 8) {
            // AC-01/AC-14: the running (or overtime) focus's typed-or-inherited intent — `nil`
            // outside a focus/overtime state or when none was ever typed.
            if let displayedIntent = controller.displayedIntent {
                Text(displayedIntent)
                    .font(.headline)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            ForEach(Self.orderedActions(for: controller.state), id: \.self) { action in
                Button(Self.label(for: action)) { controller.perform(action) }
                    .buttonStyle(.bordered)
                    .frame(maxWidth: .infinity)
                    .shortcutHint(Self.hint(for: action, from: shortcutHints))
            }
        }
        .padding(12)
    }

    /// The state's valid actions in a stable display order — the exact list the view renders, so an
    /// invalid-for-state control can never appear (AC-04). Pure, hence unit-testable.
    static func orderedActions(for state: TimerState) -> [SessionAction] {
        let valid = SessionAction.validActions(for: state)
        return displayOrder.filter(valid.contains)
    }

    /// The help text and accessibility hint a control carries — what `body` applies, so a test
    /// reads exactly that.
    static func hint(for action: SessionAction, from hints: ShortcutHints?) -> String? {
        hints?.hint(for: action)
    }

    private static let displayOrder: [SessionAction] =
        [.start, .pause, .resume, .startNext, .finishOvertime, .convertToBreak, .endEarly, .stop]

    private static func label(for action: SessionAction) -> String {
        switch action {
        case .start:          return "Start"
        case .pause:          return "Pause"
        case .resume:         return "Resume"
        case .startNext:      return "Start Next"
        case .finishOvertime: return "Finish"
        case .convertToBreak: return "Convert to Break"
        case .endEarly:       return "End Early"
        case .stop:           return "Stop"
        }
    }
}
