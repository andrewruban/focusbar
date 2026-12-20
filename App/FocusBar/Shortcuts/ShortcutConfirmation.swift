import FocusCore
import Foundation

/// Shows one text and announces it to assistive technology; `dismiss()` hides it. The adapter is
/// `ShortcutConfirmationPanel`; tests use a recording presenter.
@MainActor
protocol ConfirmationPresenting: AnyObject {
    /// Shows `text`, replacing whatever is shown, and posts it as an announcement.
    func present(_ text: String)
    func dismiss()
}

/// A cancellable delayed action.
struct ScheduledDelay {
    let cancel: @MainActor () -> Void
}

/// Runs an action after a delay — the confirmation's injected clock, so its lifetimes are tested
/// without waiting.
@MainActor
protocol DelayScheduling: AnyObject {
    func schedule(after delay: Duration, _ action: @escaping @MainActor () -> Void) -> ScheduledDelay
}

/// The production `DelayScheduling`: a main-actor `Task` that sleeps, cancelled on `cancel`.
@MainActor
final class TaskDelayScheduler: DelayScheduling {
    func schedule(after delay: Duration, _ action: @escaping @MainActor () -> Void) -> ScheduledDelay {
        let task = Task { @MainActor in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            action()
        }
        return ScheduledDelay { task.cancel() }
    }
}

/// The shortcut confirmation's lifetime rules (global-hotkeys AC-03, AC-14, AC-05): one text at a
/// time; a newer one replaces the current one at once and starts its own lifetime; a timed one
/// lasts 2 s, or 4 s when it carries the history notice; the "press again" text has no timer — it
/// stays exactly as long as its finish request can still be completed, and `requestLapsed()` ends
/// it.
@MainActor
final class ShortcutConfirmation {
    static let lifetime: Duration = .seconds(2)
    static let lifetimeWithHistoryNotice: Duration = .seconds(4)

    private let presenter: any ConfirmationPresenting
    private let scheduler: any DelayScheduling
    private var pendingDismissal: ScheduledDelay?
    private var isShowingPressAgain = false

    init(presenter: any ConfirmationPresenting, scheduler: any DelayScheduling) {
        self.presenter = presenter
        self.scheduler = scheduler
    }

    func show(_ text: String, carriesHistoryNotice: Bool = false) {
        replace(with: text)
        pendingDismissal = scheduler.schedule(
            after: carriesHistoryNotice ? Self.lifetimeWithHistoryNotice : Self.lifetime
        ) { [weak self] in self?.dismiss() }
    }

    func showPressAgain(_ text: String) {
        replace(with: text)
        isShowingPressAgain = true
    }

    /// The finish request lapsed. Dismisses the "press again" text if it is still the one shown;
    /// a confirmation that already replaced it keeps its own lifetime.
    func requestLapsed() {
        guard isShowingPressAgain else { return }
        dismiss()
    }

    private func replace(with text: String) {
        pendingDismissal?.cancel()
        pendingDismissal = nil
        isShowingPressAgain = false
        presenter.present(text)
    }

    private func dismiss() {
        pendingDismissal?.cancel()
        pendingDismissal = nil
        isShowingPressAgain = false
        presenter.dismiss()
    }
}

/// The confirmation's words (global-hotkeys AC-03, AC-04, AC-10, AC-14). Takes the command and the
/// state after it — never the session's title — so the task name can never appear over another
/// app (spec §6.1). Times use the menu bar's `mm:ss`.
enum ShortcutConfirmationText {
    static func performed(_ command: ShortcutCommand, newState: TimerState) -> String {
        switch command {
        case .endEarly: return "Focus ended early"
        case .finishOvertime: return "Focus finished"
        case .pause: return describe(newState, verb: "paused")
        case .resume: return describe(newState, verb: "resumed")
        case .startStoredLength, .startNext: return describe(newState, verb: "started")
        }
    }

    static func pressAgain(_ command: ShortcutCommand) -> String {
        command == .finishOvertime ? "Press again to finish the focus" : "Press again to end the focus early"
    }

    static func refused(_ reason: ShortcutRefusal) -> String {
        switch reason {
        case .overtimeEndsWithFinishOrConvert: return "Overtime ends with Finish or Convert to Break"
        case .noFocusToFinish: return "No focus to finish"
        case .resumeBeforeFinishing: return "Resume the focus before finishing it"
        case .breakIsNotFinished: return "A break is paused or stopped, not finished"
        case .startWaitsForReset: return "Starting waits for the reset to finish"
        }
    }

    /// A press held back by a wake realignment that did not settle in time (ADR-0004).
    static let catchingUpAfterSleep = "FocusBar is catching up after sleep — press again"

    /// AC-14: the popover's own history notice, added on a second line.
    static func withHistoryNotice(_ text: String) -> String {
        text + "\n" + NoticeBannerView.text(for: .historyUnavailable)
    }

    private static func describe(_ state: TimerState, verb: String) -> String {
        let segment: String
        switch state {
        case .focus, .overtime: segment = "Focus"
        case .breakRunning: segment = "Break"
        case .paused(let paused): segment = paused.segment == .focus ? "Focus" : "Break"
        case .idle, .awaitingNext: return "Ready"
        }
        return "\(segment) \(verb) · \(TitleFormatter.timeText(for: state))"
    }
}
