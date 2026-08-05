import Foundation
import Observation
import FocusCore

/// The **only** path to the `SessionStoring` store (ADR-0004, sad.md §5) — every write, whether
/// triggered by a transition, restore, wake, or exit, goes through this type. That is not
/// tidiness: it is the component that counts *consecutive* write failures for AC-10, so a write
/// that bypassed it would be a failure nothing counts.
@MainActor
final class SessionPersistenceCoordinator {

    private let store: any SessionStoring
    private weak var controller: SessionController?

    /// The last state *case* observed — compared by case, never by payload, since
    /// `.focus(remaining:)` changes its associated value every tick with no case change owed.
    private var lastCase: TimerStateCase?

    /// Consecutive failed writes across **every** write path (transition, restore, wake, exit) —
    /// the AC-10 counter. Reset to zero on any success.
    private(set) var consecutiveFailures = 0

    init(store: any SessionStoring) {
        self.store = store
    }

    /// Wires this coordinator to observe `controller`'s state changes. Called once, from the
    /// composition root (T11).
    func attach(to controller: SessionController) {
        self.controller = controller
        self.lastCase = TimerStateCase(controller.state)
        controller.onStateChange = { [weak self] state, session in
            guard let self else { return }
            Task { await self.handleStateChange(state, emitting: session) }
        }
    }

    /// The transition-write path (flow 2). A same-case tick with no emitted record owes nothing —
    /// 0 writes per tick (spec §6). A case change, an emitted record, or both owe exactly one
    /// store call.
    func handleStateChange(_ state: TimerState, emitting session: FocusSession?) async {
        let currentCase = TimerStateCase(state)
        let isTransition = currentCase != lastCase
        lastCase = currentCase
        guard isTransition || session != nil else { return }
        guard let controller else { return }

        do {
            if let session {
                try await store.recordCompletedFocus(session, advancingTo: controller.snapshot())
            } else {
                try await store.saveLiveSnapshot(controller.snapshot())
            }
            consecutiveFailures = 0
        } catch {
            await recordWriteFailure()
        }
    }

    /// AC-10: at exactly 2 consecutive failures, best-effort mark the write-failure notice
    /// pending (ADR-0005) — if that write also fails, the notice simply doesn't persist this
    /// session; the engine and the timer are never affected either way.
    private func recordWriteFailure() async {
        consecutiveFailures += 1
        if consecutiveFailures == 2 {
            try? await store.setNoticePending(.writeFailure, true)
        }
    }
}

/// The case-only view of `TimerState` — the transition-detection comparator. Deliberately
/// discards every associated value (`remaining`, `elapsed`, …), which is what keeps a same-case
/// tick from ever looking like a transition.
enum TimerStateCase: Equatable {
    case idle, focus, overtime, breakRunning, paused, awaitingNext

    init(_ state: TimerState) {
        switch state {
        case .idle: self = .idle
        case .focus: self = .focus
        case .overtime: self = .overtime
        case .breakRunning: self = .breakRunning
        case .paused: self = .paused
        case .awaitingNext: self = .awaitingNext
        }
    }
}
