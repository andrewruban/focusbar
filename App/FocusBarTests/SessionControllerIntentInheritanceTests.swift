import Testing
import Foundation
import FocusCore
@testable import FocusBar

/// T13 (AC-14/AC-15): a chained focus (via `startNext()` or auto-start) displays the immediately
/// preceding MANUAL focus's intent, in-memory only — `displayedIntent` is never persisted and
/// `FocusCore` is untouched (sad.md's "modifies zero FocusCore types").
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
