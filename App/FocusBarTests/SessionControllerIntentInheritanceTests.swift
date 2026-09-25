import Testing
import Foundation
import FocusCore
@testable import FocusBar

/// T13 (AC-14/AC-15): a chained focus (via `startNext()` or auto-start) displays the immediately
/// preceding MANUAL focus's intent.
///
/// Scope of THIS suite is the in-memory display half — `SessionController.displayedIntent` and
/// `inheritedIntentToRecord`. The PERSISTED half lives in
/// `SessionPersistenceCoordinatorChainedIntentTests` (app bundle) and
/// `SessionStoreUpdateTitleTests` (FocusData).
///
/// Corrected (review round 4, R4-F13): this header claimed the intent "is never persisted and
/// `FocusCore` is untouched", quoting a `sad.md` sentence that `sad.md` now explicitly retracts —
/// R2-F3 added `SessionStoring.updateSessionTitle` and the chained intent IS written to the
/// session's own row. Round 3's R3-F1 flagged this same header for claiming the opposite of the
/// truth; the claim outlived the first correction.
@MainActor
@Suite struct SessionControllerIntentInheritanceTests {

    private func makeCommitted(
        focusDuration: Duration = .seconds(1),
        shortBreakDuration: Duration = .seconds(1),
        longBreakDuration: Duration = .seconds(1),
        focusesBeforeLongBreak: Int = 4,
        overtimeEnabled: Bool = false,
        autoStartEnabled: Bool = false
    ) -> AppSettings {
        AppSettings(
            focusDuration: focusDuration, shortBreakDuration: shortBreakDuration,
            longBreakDuration: longBreakDuration, focusesBeforeLongBreak: focusesBeforeLongBreak,
            overtimeEnabled: overtimeEnabled, autoStartEnabled: autoStartEnabled
        )
    }

    @Test("a manually started focus displays its own typed intent")
    func manualStartDisplaysItsOwnIntent() {
        let sut = SessionController(clock: TestClock())
        sut.start(focusDuration: .seconds(1500), title: "deep-work block")
        #expect(sut.displayedIntent == "deep-work block")
    }

    @Test("startNext chains into the next focus carrying the preceding manual focus's intent (AC-14)")
    func startNextInheritsPrecedingManualIntent() {
        let clock = TestClock()
        let sut = SessionController(clock: clock)
        sut.applyCommittedSettings(makeCommitted(autoStartEnabled: false), isLaunchSeed: true)
        sut.start(focusDuration: .seconds(1), title: "write the report")

        clock.advance(by: .seconds(1))
        _ = sut.tick() // focus completes -> awaitingNext(next: .shortBreak)
        sut.startNext() // opens the break — no intent shown for a break
        #expect(sut.displayedIntent == nil)

        clock.advance(by: .seconds(1))
        _ = sut.tick() // break completes -> awaitingNext(next: .focus)
        sut.startNext() // chains into the next focus, unattended

        guard case .focus = sut.state else { Issue.record("expected .focus, got \(sut.state)"); return }
        #expect(sut.displayedIntent == "write the report", "the chained focus must display the preceding MANUAL focus's intent, unedited")
    }

    @Test("auto-start chains into the next focus carrying the preceding manual focus's intent, across intervening breaks (AC-14)")
    func autoStartInheritsAcrossInterveningBreaks() {
        let clock = TestClock()
        let sut = SessionController(clock: clock)
        sut.applyCommittedSettings(makeCommitted(autoStartEnabled: true), isLaunchSeed: true)
        sut.start(focusDuration: .seconds(1), title: "write the report")

        clock.advance(by: .seconds(1))
        _ = sut.tick() // focus completes; auto-start chains straight into the break
        guard case .breakRunning = sut.state else { Issue.record("expected .breakRunning, got \(sut.state)"); return }

        clock.advance(by: .seconds(1))
        _ = sut.tick() // break completes; auto-start chains straight into the next focus
        guard case .focus = sut.state else { Issue.record("expected .focus, got \(sut.state)"); return }

        #expect(sut.displayedIntent == "write the report")
    }

    @Test("a manual start with a different intent breaks the chain (AC-14)")
    func manualStartWithDifferentIntentBreaksTheChain() {
        let sut = SessionController(clock: TestClock())
        sut.start(focusDuration: .seconds(1500), title: "write the report")
        _ = sut.endFocus()

        sut.start(focusDuration: .seconds(1500), title: "review PRs")
        #expect(sut.displayedIntent == "review PRs")
    }

    @Test("a manual start with a blank intent breaks the chain to no intent (AC-14)")
    func manualStartWithBlankIntentBreaksTheChain() {
        let sut = SessionController(clock: TestClock())
        sut.start(focusDuration: .seconds(1500), title: "write the report")
        _ = sut.endFocus()

        sut.start(focusDuration: .seconds(1500), title: nil)
        #expect(sut.displayedIntent == nil)
    }

    @Test("pausing a titled focus keeps its intent displayed, and it survives resume (review round 2 R2-F5, round 3 R3-F4)")
    func pausingATitledFocusKeepsItsIntentDisplayed() {
        let sut = SessionController(clock: TestClock())
        sut.start(focusDuration: .seconds(1500), title: "deep-work block")
        #expect(sut.displayedIntent == "deep-work block", "sanity: the intent shows while running")

        sut.pause()
        #expect(
            sut.displayedIntent == "deep-work block",
            "a paused FOCUS is still the same running segment (AC-01: shown 'for the session's duration') — pausing must not blank it, only for it to reappear on resume"
        )

        sut.resume()
        #expect(sut.displayedIntent == "deep-work block", "the intent must survive the pause/resume round-trip unedited")
    }

    enum OvertimeIntentSource: String, CaseIterable, Sendable { case typed, inherited }

    /// Overtime is the same focus running on (review round 11, R11-F1). This suite defaults
    /// `overtimeEnabled: false`, and nothing ticked a titled focus into `.overtime`, so dropping
    /// `.overtime` from `refresh`'s `displayedIntent` condition (mutation SC-noOvertimeIntent) passed
    /// the full bundle — with overtime on, the production default, the name would vanish at the
    /// planned length for the rest of the session (AC-01: "for the session's duration"). Both a
    /// typed name and an inherited one (AC-14), since the chained focus reaches overtime the same way.
    @Test("a titled focus running into overtime keeps its intent displayed — typed or inherited (AC-01/AC-14, review round 11 R11-F1)", arguments: OvertimeIntentSource.allCases)
    func overtimeKeepsTheIntentDisplayed(source: OvertimeIntentSource) {
        let clock = TestClock()
        let sut = SessionController(clock: clock)
        sut.applyCommittedSettings(makeCommitted(overtimeEnabled: true, autoStartEnabled: false), isLaunchSeed: true)
        sut.start(focusDuration: .seconds(1), title: "write the report")
        if source == .inherited {
            clock.advance(by: .seconds(1))
            _ = sut.tick()     // -> .overtime
            _ = sut.finishOvertime() // -> .awaitingNext(next: .shortBreak)
            sut.startNext()    // -> the break
            clock.advance(by: .seconds(1))
            _ = sut.tick()     // -> .awaitingNext(next: .focus)
            sut.startNext()    // -> the chained focus, carrying the intent
        }
        guard case .focus = sut.state else { Issue.record("sanity: expected a running focus, got \(sut.state)"); return }

        clock.advance(by: .seconds(1))
        _ = sut.tick()
        guard case .overtime = sut.state else { Issue.record("sanity: overtime on must carry the finished focus into .overtime, got \(sut.state)"); return }

        #expect(sut.displayedIntent == "write the report", "the \(source.rawValue) name must stay visible through overtime — it is the same focus running on")
    }

    @Test("inheriting an intent into a chained focus is unaffected by a mid-chain rhythm edit (AC-15)")
    func inheritedIntentUnaffectedByMidChainRhythmEdit() {
        let clock = TestClock()
        let sut = SessionController(clock: clock)
        sut.applyCommittedSettings(makeCommitted(autoStartEnabled: true), isLaunchSeed: true)
        sut.start(focusDuration: .seconds(1), title: "write the report")

        clock.advance(by: .seconds(1))
        _ = sut.tick() // chains into the break
        guard case .breakRunning = sut.state else { Issue.record("expected .breakRunning, got \(sut.state)"); return }

        sut.applyCommittedSettings(makeCommitted(focusDuration: .seconds(3000), autoStartEnabled: true))

        clock.advance(by: .seconds(1))
        _ = sut.tick() // chains into the next focus, at the newly committed duration
        guard case .focus = sut.state else { Issue.record("expected .focus, got \(sut.state)"); return }

        #expect(sut.displayedIntent == "write the report", "the rhythm edit must not touch the inherited intent")
    }
}
