import FocusCore
import Foundation
import Observation

/// Owns the global shortcuts at run time (global-hotkeys SAD §5): the registrar, the press filter
/// and interpreter, the press queue, the confirmation, and what the settings window shows as each
/// shortcut's availability.
///
/// A press goes: raw key-down → `ShortcutPressFilter` (repeats dropped) → the queue, in arrival
/// order → wait for any wake realignment, at most `wakeSettleTimeout` (ADR-0004) →
/// `ShortcutPressInterpreter` against the timer facts of that moment (ADR-0002) → a popover action
/// issued through `SessionController.issuingFromShortcut(_:)` (ADR-0003) → a confirmation.
@MainActor
@Observable
final class GlobalShortcutController {
    /// How long a press waits for a wake realignment before it is refused (ADR-0004, AC-09).
    static let wakeSettleTimeout: Duration = .seconds(2)

    @ObservationIgnored private let session: SessionController
    @ObservationIgnored private let persistence: SessionPersistenceCoordinator
    @ObservationIgnored private let registrar: any GlobalShortcutRegistering
    @ObservationIgnored private weak var sides: PopoverSideModel?
    @ObservationIgnored private let confirmation: ShortcutConfirmation
    @ObservationIgnored private let scheduler: any DelayScheduling
    @ObservationIgnored private let wakeSettleTimeout: Duration

    @ObservationIgnored private var filter = ShortcutPressFilter()
    @ObservationIgnored private var interpreter = ShortcutPressInterpreter()
    @ObservationIgnored private var queueTail: Task<Void, Never>?
    @ObservationIgnored private var pendingExpiry: ScheduledDelay?
    /// Identifies the current observation of the armed request; an older one that fires after a
    /// newer arm simply stops, so a re-armed request is never watched twice.
    @ObservationIgnored private var observationToken = 0
    /// Key-down times of finish presses received but not yet interpreted, in arrival order. The
    /// window's lapse waits for any of them inside the window: the key-down time decides a press,
    /// not when its turn in the queue comes (ADR-0004, review F5).
    @ObservationIgnored private var queuedFinishKeyDowns: [ContinuousClock.Instant] = []
    /// The window's lapse fired while such a press was queued; applied once it has been handled.
    @ObservationIgnored private var isLapseDeferred = false

    /// Whether the shortcuts are on in this run — set by `setEnabled(_:)`.
    private(set) var isEnabled = false
    /// Set for good by `releaseAll()`: the app is quitting, and nothing may claim again — not the
    /// launch claim still waiting on the restore `terminate` also waits on, nor a reset finishing
    /// during the quit (global-hotkeys review F1).
    @ObservationIgnored private var isTerminating = false
    /// The outcome of the last claim per shortcut, kept only while on.
    private var availabilities: [GlobalShortcut: ShortcutAvailability] = [:]

    init(
        session: SessionController, persistence: SessionPersistenceCoordinator,
        registrar: any GlobalShortcutRegistering, sides: PopoverSideModel?,
        confirmation: ShortcutConfirmation, scheduler: any DelayScheduling,
        wakeSettleTimeout: Duration = GlobalShortcutController.wakeSettleTimeout
    ) {
        self.session = session
        self.persistence = persistence
        self.registrar = registrar
        self.sides = sides
        self.confirmation = confirmation
        self.scheduler = scheduler
        self.wakeSettleTimeout = wakeSettleTimeout
        registrar.onEvent = { [weak self] event in self?.receive(event) }
    }

    // MARK: On, off, availability

    /// `nil` while the shortcuts are off; otherwise the outcome of the last claim. Only
    /// `.available` means FocusBar holds the combination (AC-07): the value comes straight from
    /// the registrar's answer to the claim, never assumed.
    func availability(of shortcut: GlobalShortcut) -> ShortcutAvailability? {
        isEnabled ? availabilities[shortcut] : nil
    }

    /// Whether `shortcut` is on and held — what the popover's hints show the combination for (AC-06).
    func isActive(_ shortcut: GlobalShortcut) -> Bool { availability(of: shortcut) == .available }

    /// Whether a first finish press is waiting for its second. Tests read it; the app shows the
    /// same fact through the "press again" confirmation.
    var isFinishPending: Bool { interpreter.pendingFinish != nil }

    /// On: claims both combinations — again each time, so turning on retries one that was refused
    /// (AC-07) — except after `releaseAll()`, when it stays off. Off: releases both, forgets any key
    /// held down and lapses a pending finish request.
    func setEnabled(_ enabled: Bool) {
        isEnabled = enabled && !isTerminating
        if isEnabled {
            var claimed: [GlobalShortcut: ShortcutAvailability] = [:]
            for shortcut in GlobalShortcut.allCases { claimed[shortcut] = registrar.claim(shortcut) }
            availabilities = claimed
        } else {
            releaseHeld()
        }
    }

    /// The quit path (AC-09): releases both and refuses every later claim, so neither combination
    /// is held for the rest of the quit, whatever finishes during it.
    func releaseAll() {
        isTerminating = true
        isEnabled = false
        releaseHeld()
    }

    private func releaseHeld() {
        for shortcut in GlobalShortcut.allCases { registrar.release(shortcut) }
        availabilities = [:]
        filter.releaseAll()
        if interpreter.lapse() { lapsePendingFinish() }
    }

    // MARK: Presses

    /// Waits until every press received so far has been handled. Tests use it; nothing in the app
    /// needs to.
    func awaitPressesHandled() async {
        while let tail = queueTail {
            await tail.value
            if queueTail == tail { return }
        }
    }

    private func receive(_ event: ShortcutKeyEvent) {
        switch event {
        case .down(let shortcut, let instant):
            // A press delivered after the switch went off (the release races the service) is ignored.
            guard isEnabled, let press = filter.keyDown(shortcut, at: instant) else { return }
            if press.shortcut == .finish { queuedFinishKeyDowns.append(press.at) }
            let previous = queueTail
            queueTail = Task { @MainActor [weak self] in
                await previous?.value
                await self?.handle(press)
            }
        case .up(let shortcut):
            filter.keyUp(shortcut)
        }
    }

    private func handle(_ press: ShortcutPress) async {
        let settled = await wakeSettles()
        // From here on the press is handled synchronously, so it no longer holds the lapse back.
        if press.shortcut == .finish, !queuedFinishKeyDowns.isEmpty { queuedFinishKeyDowns.removeFirst() }
        // Checked again here, after the wait: `receive` checked the switch when the key went down,
        // but turning it off, or the quit's `releaseAll()`, may have come while this press waited
        // for a realignment (review round 2, N1). After the line above, so the queued key-downs
        // stay in step with the queue.
        guard isEnabled else { return }
        defer { applyDeferredLapse() }
        guard settled else {
            confirmation.show(ShortcutConfirmationText.catchingUpAfterSleep)
            return
        }
        let wasPending = interpreter.pendingFinish != nil
        let outcome = interpreter.interpret(press, facts: facts())
        if wasPending, interpreter.pendingFinish == nil { pendingExpiry?.cancel() }
        switch outcome {
        case .perform(let command, let showsHistoryNotice):
            perform(command, showsHistoryNotice: showsHistoryNotice)
        case .armFinish(let command):
            confirmation.showPressAgain(ShortcutConfirmationText.pressAgain(command))
            watchPendingFinish(armedAt: press.at)
        case .refuse(let reason):
            confirmation.show(ShortcutConfirmationText.refused(reason))
        }
    }

    private func facts() -> ShortcutTimerFacts {
        ShortcutTimerFacts(
            state: session.state, segmentGeneration: session.segmentGeneration,
            isStartLatchHeld: session.isStartLatched, isHistoryUnavailable: !persistence.canReachStoredData
        )
    }

    private func perform(_ command: ShortcutCommand, showsHistoryNotice: Bool) {
        let generationBefore = session.segmentGeneration
        session.issuingFromShortcut {
            switch command {
            case .startStoredLength:
                // The popover's "Start (N m)" button uses the stored focus length; production
                // seeds it before shortcuts are claimed, so the fallback mirrors
                // `SessionController.start`'s own un-seeded default rather than a real path.
                let duration = session.lastAppliedSettings?.focusDuration ?? RhythmPreset.deepWork.focusDuration
                session.start(focusDuration: duration, title: sides?.draftTitle)
                // As `PopoverView.focusPicker`: the form empties only after a start that left idle.
                if case .idle = session.state { return }
                sides?.discardTimerDraft()
            case .pause, .resume, .startNext, .endEarly, .finishOvertime:
                session.perform(command.sessionAction)
            }
        }
        if command == .startStoredLength || command == .startNext, session.segmentGeneration == generationBefore {
            // A start that began no segment was refused by the start latch. The interpreter already
            // refuses while the latch is held, so this is a backstop for a refusal it could not
            // see — say why, as AC-10 asks, rather than confirm a start that did not happen.
            confirmation.show(ShortcutConfirmationText.refused(.startWaitsForReset))
            return
        }
        let text = ShortcutConfirmationText.performed(command, newState: session.state)
        confirmation.show(showsHistoryNotice ? ShortcutConfirmationText.withHistoryNotice(text) : text,
                          carriesHistoryNotice: showsHistoryNotice)
    }

    // MARK: Wake

    /// Races the coordinator's `awaitWakeSettled()` against `wakeSettleTimeout`. Unstructured
    /// tasks, because awaiting a task's value cannot be cancelled: a task group would wait for the
    /// realignment anyway before returning.
    private func wakeSettles() async -> Bool {
        let race = WakeRace()
        let persistence = self.persistence
        let timeout = wakeSettleTimeout
        return await withCheckedContinuation { continuation in
            race.continuation = continuation
            Task { @MainActor in
                await persistence.awaitWakeSettled()
                race.finish(true)
            }
            Task { @MainActor in
                try? await Task.sleep(for: timeout)
                race.finish(false)
            }
        }
    }

    // MARK: Pending finish

    /// Watches the armed request so its "press again" text goes the moment it lapses (AC-05):
    /// at the end of the window — or, if a finish press that went down inside it is still queued,
    /// once that press has been handled — and on any state change that ends it (a pause, the roll
    /// into overtime, a new segment), seen through observation tracking.
    private func watchPendingFinish(armedAt: ContinuousClock.Instant) {
        pendingExpiry?.cancel()
        isLapseDeferred = false
        let remaining = ShortcutPressInterpreter.finishWindow - (ContinuousClock.now - armedAt)
        pendingExpiry = scheduler.schedule(after: max(remaining, .zero) + .milliseconds(1)) { [weak self] in
            guard let self else { return }
            if hasQueuedFinishPressInWindow(of: armedAt) {
                isLapseDeferred = true
                return
            }
            expirePendingFinish(armedAt: armedAt)
        }
        observationToken += 1
        observeSegment(token: observationToken)
    }

    private func hasQueuedFinishPressInWindow(of armedAt: ContinuousClock.Instant) -> Bool {
        queuedFinishKeyDowns.contains { $0 - armedAt <= ShortcutPressInterpreter.finishWindow }
    }

    private func expirePendingFinish(armedAt: ContinuousClock.Instant) {
        if interpreter.expire(at: armedAt.advanced(by: ShortcutPressInterpreter.finishWindow + .milliseconds(1))) {
            lapsePendingFinish()
        }
    }

    /// After a press is handled: a lapse the window deferred for it applies now, unless another
    /// queued press inside the window still holds it. A press that finished or re-armed left
    /// nothing to lapse; one refused while the wake was catching up leaves the request, which
    /// lapses here.
    private func applyDeferredLapse() {
        guard isLapseDeferred, let pending = interpreter.pendingFinish,
              !hasQueuedFinishPressInWindow(of: pending.armedAt) else { return }
        isLapseDeferred = false
        expirePendingFinish(armedAt: pending.armedAt)
    }

    private func observeSegment(token: Int) {
        guard token == observationToken, interpreter.pendingFinish != nil else { return }
        withObservationTracking {
            _ = session.state
            _ = session.segmentGeneration
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, token == observationToken else { return }
                if interpreter.observe(facts()) {
                    lapsePendingFinish()
                } else {
                    observeSegment(token: token)
                }
            }
        }
    }

    private func lapsePendingFinish() {
        isLapseDeferred = false
        pendingExpiry?.cancel()
        pendingExpiry = nil
        confirmation.requestLapsed()
    }
}

/// Resumes its continuation once, with whichever result arrives first.
@MainActor
private final class WakeRace {
    var continuation: CheckedContinuation<Bool, Never>?
    func finish(_ settled: Bool) {
        continuation?.resume(returning: settled)
        continuation = nil
    }
}
