import Foundation
import Observation
import FocusCore

/// The central observation seam (ADR-0001): a single `@Observable @MainActor` owner that mutates
/// the value-type `TimerEngine` and re-publishes `state` after every command. Confining all engine
/// access to the main actor satisfies the engine contract's one-actor rule (contract §4). The async
/// tick loop (T3), the state-valid action set (T4), and the display title (T5) attach in later tasks.
@Observable
@MainActor
final class SessionController {

    /// The engine's current state, re-read after each command. SwiftUI + the status item observe this.
    private(set) var state: TimerState

    /// The owned value-type engine. Private — callers drive it only through the wrappers below.
    private var engine: TimerEngine

    /// The tick cadence while counting (spec §6 NFR ≤1s). Injectable so tests use a short interval.
    private let tickInterval: Duration

    /// The async tick loop (ADR-0002). Non-nil **only** while a segment is counting; cancelled and
    /// released the instant the state stops counting, so no wakeup is retained (the 0-idle-cost NFR).
    @ObservationIgnored private var tickTask: Task<Void, Never>?

    init(clock: any Clock, tickInterval: Duration = .seconds(1)) {
        let engine = TimerEngine(clock: clock)
        self.engine = engine
        self.state = engine.state
        self.tickInterval = tickInterval
    }

    deinit { tickTask?.cancel() }

    // MARK: Commands — wrap the engine surface (contract §2): mutate, then re-read `state`.

    /// Start a focus of the picked duration, building `AppSettings` from the fixed MVP defaults
    /// (spec §1¶3 / sad §4). A non-positive duration is guarded in the picker (T7); should one slip
    /// through, the engine throws (AC-07) and the caught error leaves the state unchanged.
    func start(focusDuration: Duration, title: String?) {
        try? engine.start(settings: .mvpDefaults(focusDuration: focusDuration), title: title)
        refresh()
    }

    func pause() { engine.pause(); refresh() }
    func resume() { engine.resume(); refresh() }
    func startNext() { try? engine.startNext(); refresh() }
    func cancel() { engine.cancel(); refresh() }

    /// End the current segment early (AC-04 reconciled edge, sad §11): a running **focus** records a
    /// partial session (`endFocus`), a running **break** is discarded to idle (`cancel`, the engine
    /// has no end-break-record command). A no-op in any other state.
    func endEarly() {
        switch state {
        case .focus: endFocus()
        case .breakRunning: cancel()
        default: break
        }
    }

    /// Dispatch a state-valid action to its engine command. `start` is excluded — it needs the
    /// picked duration + title and is issued via `start(focusDuration:title:)` from the picker (T7).
    func perform(_ action: SessionAction) {
        switch action {
        case .start: break
        case .pause: pause()
        case .resume: resume()
        case .endEarly: endEarly()
        case .stop: cancel()
        case .finishOvertime: finishOvertime()
        case .convertToBreak: convertToBreak()
        case .startNext: startNext()
        }
    }

    /// The commands valid in the current state — the popover (T8) renders only these (AC-04).
    var validActions: Set<SessionAction> { SessionAction.validActions(for: state) }

    @discardableResult func tick() -> FocusSession? { defer { refresh() }; return engine.tick() }
    @discardableResult func endFocus() -> FocusSession? { defer { refresh() }; return engine.endFocus() }
    @discardableResult func finishOvertime() -> FocusSession? { defer { refresh() }; return engine.finishOvertime() }
    @discardableResult func convertToBreak() -> FocusSession? { defer { refresh() }; return engine.convertToBreak() }

    // MARK: Tick-loop gating

    /// Re-read the engine's state and re-gate the tick loop. Every command funnels through here, so
    /// the loop is (re)started or cancelled exactly when the state crosses the counting boundary.
    private func refresh() {
        state = engine.state
        syncTickLoop()
    }

    private var isCounting: Bool {
        switch state {
        case .focus, .overtime, .breakRunning: return true
        case .idle, .paused, .awaitingNext: return false
        }
    }

    /// Start the loop on entering a counting state; cancel and release it on leaving one. Idempotent:
    /// staying within counting (e.g. focus→overtime) keeps the same task; leaving retains nothing.
    private func syncTickLoop() {
        if isCounting {
            guard tickTask == nil else { return }
            let interval = tickInterval
            tickTask = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: interval)
                    if Task.isCancelled { break }
                    self?.tick()
                }
            }
        } else {
            tickTask?.cancel()
            tickTask = nil
        }
    }
}

/// The user-facing commands, decoupled from the engine's method names so the popover (T8) can
/// derive its controls from a state and dispatch back through `SessionController.perform`. The
/// valid set per state is the AC-04 table; the engine independently backstops any stray command as
/// a silent no-op (contract §2.1) — this map removes the *offering*, not the safety net.
enum SessionAction: Hashable, CaseIterable {
    case start, pause, resume, endEarly, stop, finishOvertime, convertToBreak, startNext

    static func validActions(for state: TimerState) -> Set<SessionAction> {
        switch state {
        case .idle:          return [.start]
        case .focus:         return [.pause, .endEarly, .stop]
        case .overtime:      return [.finishOvertime, .convertToBreak, .stop]
        case .breakRunning:  return [.pause, .stop]
        case .paused:        return [.resume, .stop]
        case .awaitingNext:  return [.startNext, .stop]
        }
    }
}

extension AppSettings {
    /// The five non-focus settings are fixed in the MVP (spec §1¶3 / sad §4): overtime **on**,
    /// auto-start **off**, 5-min short / 15-min long break, long break every **4** focuses. Only the
    /// focus duration is user-chosen (the picker, T7). Settings editing/persistence is a later feature.
    static func mvpDefaults(focusDuration: Duration) -> AppSettings {
        AppSettings(
            focusDuration: focusDuration,
            shortBreakDuration: .seconds(300),
            longBreakDuration: .seconds(900),
            focusesBeforeLongBreak: 4,
            overtimeEnabled: true,
            autoStartEnabled: false
        )
    }
}
