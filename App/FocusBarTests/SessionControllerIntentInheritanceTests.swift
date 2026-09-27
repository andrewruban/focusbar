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

    /// AC-14: "across any number of intervening breaks", and "each chained focus's own completed
    /// record carries that inherited name" (review round 19, R19-S3). Every other chain test stops at
    /// the FIRST chained focus, so clearing the inherited intent once a chained focus completes
    /// (the chain dying after one hop) was reasoned to pass them all — not run before this test
    /// existed (corrected, review round 20, R20-Q1: this said "passed the full bundle").
    @Test("the inherited intent survives a second hop: chained focus #2 displays it and each chained completion hands it to the record (AC-14, R19-S3)")
    func inheritedIntentSurvivesASecondHop() {
        let clock = TestClock()
        let sut = SessionController(clock: clock)
        sut.applyCommittedSettings(makeCommitted(autoStartEnabled: true), isLaunchSeed: true)
        sut.start(focusDuration: .seconds(1), title: "write the report")

        clock.advance(by: .seconds(1))
        _ = sut.tick() // manual focus completes -> break
        clock.advance(by: .seconds(1))
        _ = sut.tick() // break completes -> chained focus #1
        guard case .focus = sut.state else { Issue.record("expected chained focus #1, got \(sut.state)"); return }

        clock.advance(by: .seconds(1))
        _ = sut.tick() // chained focus #1 completes -> break
        #expect(sut.inheritedIntentToRecord == "write the report", "chained focus #1's own record must carry the inherited name")
        clock.advance(by: .seconds(1))
        _ = sut.tick() // break completes -> chained focus #2
        guard case .focus = sut.state else { Issue.record("expected chained focus #2, got \(sut.state)"); return }
        #expect(sut.displayedIntent == "write the report", "a second hop must still display the preceding MANUAL focus's intent")

        clock.advance(by: .seconds(1))
        _ = sut.tick() // chained focus #2 completes
        #expect(sut.inheritedIntentToRecord == "write the report", "chained focus #2's own record must carry the inherited name too")
    }

    /// AC-15's own Given and Then (review round 19, R19-S3): the edit is made "while that chained
    /// focus is running", and the rhythm change "is still stated as applying only from the next
    /// segment". `inheritedIntentUnaffectedByMidChainRhythmEdit` edits during the preceding break,
    /// and a later tick recomputes the displayed intent — so clearing it inside
    /// `applyCommittedSettings` was reasoned to pass it, not run (corrected, review round 20,
    /// R20-Q1: this said it "passed").
    @Test("a rhythm edit while the chained focus runs leaves its inherited intent displayed and is stated as applying from the next segment (AC-15, R19-S3)")
    func rhythmEditDuringTheChainedFocusKeepsItsIntentAndFlagsTheNextSegment() {
        let clock = TestClock()
        let sut = SessionController(clock: clock)
        sut.applyCommittedSettings(makeCommitted(autoStartEnabled: true), isLaunchSeed: true)
        sut.start(focusDuration: .seconds(1), title: "write the report")
        clock.advance(by: .seconds(1))
        _ = sut.tick() // -> break
        clock.advance(by: .seconds(1))
        _ = sut.tick() // -> chained focus, now running
        guard case .focus = sut.state else { Issue.record("expected the chained focus, got \(sut.state)"); return }
        #expect(!sut.hasPendingSegmentRhythmChange, "sanity: no change is pending before the edit")

        sut.applyCommittedSettings(makeCommitted(focusDuration: .seconds(3000), autoStartEnabled: true))

        // No tick between the edit and these reads.
        #expect(sut.displayedIntent == "write the report", "the rhythm edit must not touch the running chained focus's inherited intent")
        #expect(sut.hasPendingSegmentRhythmChange, "the rhythm change must still be stated as applying from the next segment")
    }
}
