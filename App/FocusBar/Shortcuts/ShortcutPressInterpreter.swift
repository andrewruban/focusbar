import FocusCore

/// What a global-shortcut press can make FocusBar do. Deliberately has no Stop and no Convert to
/// Break: a shortcut only ever does what the popover's matching control does (global-hotkeys AC-04,
/// ADR-0002), and those two are not behind either shortcut.
enum ShortcutCommand: Equatable, Sendable {
    /// Start a focus of the stored focus length — the popover start form's button for it.
    case startStoredLength
    case pause
    case resume
    case startNext
    case endEarly
    case finishOvertime

    /// The popover action this command is. The interpreter derives every command FROM
    /// `SessionAction.validActions(for:)`, so a command the popover does not offer in the current
    /// state cannot be produced at all.
    var sessionAction: SessionAction {
        switch self {
        case .startStoredLength: return .start
        case .pause: return .pause
        case .resume: return .resume
        case .startNext: return .startNext
        case .endEarly: return .endEarly
        case .finishOvertime: return .finishOvertime
        }
    }

    fileprivate init?(_ action: SessionAction) {
        switch action {
        case .start: self = .startStoredLength
        case .pause: self = .pause
        case .resume: self = .resume
        case .startNext: self = .startNext
        case .endEarly: self = .endEarly
        case .finishOvertime: self = .finishOvertime
        case .stop, .convertToBreak: return nil
        }
    }
}

/// Why a press changed nothing (global-hotkeys AC-04, AC-10). The confirmation turns each into
/// plain language; the interpreter only names the reason.
enum ShortcutRefusal: Equatable, Sendable {
    /// Start/pause during overtime: overtime is ended with Finish or Convert to Break.
    case overtimeEndsWithFinishOrConvert
    /// Finish while idle or resting between segments.
    case noFocusToFinish
    /// Finish on a paused focus: it is resumed before it is finished.
    case resumeBeforeFinishing
    /// Finish on a break, running or paused: a break is paused, resumed or stopped, never finished.
    case breakIsNotFinished
    /// A start while a reset of local data holds the start latch (`app-chrome-settings` AC-12).
    case startWaitsForReset
}

/// The interpreter's answer to one press.
enum ShortcutOutcome: Equatable, Sendable {
    /// Issue `command`. `showsHistoryNotice` is true when the history is unavailable this launch
    /// and the command leaves a focus running (AC-14).
    case perform(ShortcutCommand, showsHistoryNotice: Bool)
    /// The first finish press: nothing changes; a second press within the window issues `command`.
    case armFinish(ShortcutCommand)
    case refuse(ShortcutRefusal)
}

/// The timer facts a press is interpreted against, read from `SessionController` and the
/// persistence coordinator at the moment the press is handled.
struct ShortcutTimerFacts: Equatable, Sendable {
    var state: TimerState
    /// `SessionController.segmentGeneration` — tells two segments of the same case apart.
    var segmentGeneration: Int
    /// A reset of local data holds `SessionController`'s start latch.
    var isStartLatchHeld: Bool
    /// The stored history could not be opened this launch, so nothing recorded will be kept.
    var isHistoryUnavailable: Bool
}

/// A first finish press waiting for its second (global-hotkeys AC-02, AC-05).
struct PendingFinish: Equatable, Sendable {
    let armedAt: ContinuousClock.Instant
    /// `.endEarly` for a running focus, `.finishOvertime` for overtime — which also records the
    /// state case the request was armed in.
    let command: ShortcutCommand
    let segmentGeneration: Int
}

/// Turns a press plus the timer facts into an outcome (global-hotkeys ADR-0002). A value type with
/// no clock and no actor: the press carries its own key-down time, and the caller feeds it state
/// changes through `observe(_:)` and the passing of time through `expire(at:)`, so every rule of
/// AC-04 and AC-05 is a plain table test.
struct ShortcutPressInterpreter {
    /// How long after the first press's key-down a second may still finish — inclusive.
    static let finishWindow: Duration = .seconds(2)

    private(set) var pendingFinish: PendingFinish?

    mutating func interpret(_ press: ShortcutPress, facts: ShortcutTimerFacts) -> ShortcutOutcome {
        switch press.shortcut {
        case .startPause:
            // Any start/pause press, accepted or refused, lapses a pending finish (AC-05).
            pendingFinish = nil
            return startPause(facts)
        case .finish:
            if let pending = pendingFinish {
                pendingFinish = nil
                if isStillCompletable(pending, at: press.at, facts: facts) {
                    return .perform(pending.command, showsHistoryNotice: false)
                }
                // Lapsed: the press is handled afresh in whatever state the timer is now in.
            }
            return firstFinishPress(press, facts)
        }
    }

    /// Feeds a state change seen between presses. Returns true when it lapsed the pending request,
    /// so the caller can dismiss the "press again" confirmation at once. A pause lapses it even if
    /// a resume follows before the next press, because the caller observes the paused state here.
    mutating func observe(_ facts: ShortcutTimerFacts) -> Bool {
        guard let pending = pendingFinish, !isSameSegment(pending, facts) else { return false }
        pendingFinish = nil
        return true
    }

    /// Lapses the pending request once the window has passed. Returns true only on the call that
    /// lapsed it.
    mutating func expire(at now: ContinuousClock.Instant) -> Bool {
        guard let pending = pendingFinish, now - pending.armedAt > Self.finishWindow else { return false }
        pendingFinish = nil
        return true
    }

    /// Drops the pending request outright — the shortcuts were turned off. Returns true when there
    /// was one.
    mutating func lapse() -> Bool {
        guard pendingFinish != nil else { return false }
        pendingFinish = nil
        return true
    }

    // MARK: Private

    private func startPause(_ facts: ShortcutTimerFacts) -> ShortcutOutcome {
        let offered = SessionAction.validActions(for: facts.state)
        guard let action = ([.start, .pause, .resume, .startNext] as [SessionAction]).first(where: offered.contains),
              let command = ShortcutCommand(action) else {
            // Overtime is the only state offering none of the four (`validActions(for:)`).
            return .refuse(.overtimeEndsWithFinishOrConvert)
        }
        if facts.isStartLatchHeld, command == .startStoredLength || command == .startNext {
            return .refuse(.startWaitsForReset)
        }
        return .perform(command, showsHistoryNotice: facts.isHistoryUnavailable && leavesAFocusRunning(command, facts.state))
    }

    private mutating func firstFinishPress(_ press: ShortcutPress, _ facts: ShortcutTimerFacts) -> ShortcutOutcome {
        let offered = SessionAction.validActions(for: facts.state)
        guard let action = ([.endEarly, .finishOvertime] as [SessionAction]).first(where: offered.contains),
              let command = ShortcutCommand(action) else {
            return .refuse(finishRefusal(for: facts.state))
        }
        pendingFinish = PendingFinish(armedAt: press.at, command: command, segmentGeneration: facts.segmentGeneration)
        return .armFinish(command)
    }

    private func isStillCompletable(_ pending: PendingFinish, at instant: ContinuousClock.Instant,
                                    facts: ShortcutTimerFacts) -> Bool {
        instant - pending.armedAt <= Self.finishWindow && isSameSegment(pending, facts)
    }

    /// Same state case (a running focus, or overtime) and same segment. The roll into overtime
    /// changes the case; a pause changes it too; a new segment of the same case changes the
    /// generation.
    private func isSameSegment(_ pending: PendingFinish, _ facts: ShortcutTimerFacts) -> Bool {
        guard facts.segmentGeneration == pending.segmentGeneration else { return false }
        switch (pending.command, facts.state) {
        case (.endEarly, .focus), (.finishOvertime, .overtime): return true
        default: return false
        }
    }

    private func leavesAFocusRunning(_ command: ShortcutCommand, _ state: TimerState) -> Bool {
        switch (command, state) {
        case (.startStoredLength, _): return true
        case (.startNext, .awaitingNext(let next)): return next == .focus
        case (.resume, .paused(let paused)): return paused.segment == .focus
        default: return false
        }
    }

    private func finishRefusal(for state: TimerState) -> ShortcutRefusal {
        switch state {
        case .paused(let paused) where paused.segment == .focus: return .resumeBeforeFinishing
        case .paused, .breakRunning: return .breakIsNotFinished
        // `.focus`/`.overtime` never reach here — both offer a finish — but are listed so the
        // switch stays exhaustive over the engine's states.
        case .idle, .awaitingNext, .focus, .overtime: return .noFocusToFinish
        }
    }
}
