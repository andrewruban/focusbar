import Testing
import Foundation
import FocusCore
@testable import FocusBar

/// T2 — the SessionController observation seam over the frozen engine (AC-01).
/// All access is on `@MainActor` (ADR-0001), so the suite is `@MainActor`.
@MainActor
@Suite struct SessionControllerTests {

    @Test("start with a positive duration enters .focus with the picked remaining (AC-01)")
    func startEntersFocus() {
        let clock = TestClock()
        let sut = SessionController(clock: clock)

        sut.start(focusDuration: .seconds(1500), title: "deep-work block")

        #expect(sut.state == .focus(remaining: .seconds(1500)))
    }

    @Test("start latches the fixed MVP defaults — overtime is on")
    func startUsesFixedDefaults() {
        // overtime on (fixed default) ⇒ crossing zero carries into overtime, not completion.
        let clock = TestClock()
        let sut = SessionController(clock: clock)

        sut.start(focusDuration: .seconds(1), title: nil)
        clock.advance(by: .seconds(2))
        _ = sut.tick()

        #expect(sut.state == .overtime(elapsed: .seconds(1)))
    }

    @Test("start carries the optional title into the recorded session")
    func startCarriesTitle() {
        let clock = TestClock()
        let sut = SessionController(clock: clock)

        sut.start(focusDuration: .seconds(1500), title: "deep-work block")
        let recorded = sut.endFocus()   // early end emits the partial FocusSession

        #expect(recorded?.title == "deep-work block")
    }

    @Test("a start rejected by the engine (non-positive duration) leaves state idle, and a later genuine start behaves as an ordinary fresh segment (review round 7, R7-8)")
    func rejectedStartLeavesStateUntouched() {
        let clock = TestClock()
        let sut = SessionController(clock: clock)
        let stored = AppSettings.mvpDefaults(focusDuration: .seconds(1500))
        sut.applyCommittedSettings(stored, isLaunchSeed: true)

        sut.start(focusDuration: .zero, title: nil) // rejected by the engine (AC-07)
        #expect(sut.state == .idle, "the caught error must leave state exactly as it was")
        #expect(
            sut.isOneShotOverrideSegment == false,
            "review round 8, R8-4c: asserted directly, in the window where the pre-R7-8 bug actually lived — reverting start's do/catch to an unconditional try? + engine.updateSettings(base) + isOneShotOverrideSegment = (focusDuration != base.focusDuration) sets this true here (.zero != the stored 1500s base), even though the start was rejected and nothing should have changed"
        )

        // A genuine start afterward, at the stored duration, must behave as an ordinary,
        // non-override first segment — not one contaminated by bookkeeping the rejected attempt
        // might otherwise have set.
        sut.start(focusDuration: .seconds(1500), title: nil)
        #expect(sut.state == .focus(remaining: .seconds(1500)))
        #expect(
            sut.restoredValuesDiffering(fromStoredRhythm: stored).isEmpty,
            "no override, no restore — an ordinary segment must report no AC-09 differences"
        )
    }
}

/// T9 — forwarding a committed rhythm to the live engine, and the AC-06/AC-07 timing state.
@MainActor
@Suite struct SessionControllerSettingsForwardingTests {

    private func makeCommitted(
        focusDuration: Duration = .seconds(3000),
        shortBreakDuration: Duration = .seconds(600),
        longBreakDuration: Duration = .seconds(1800),
        focusesBeforeLongBreak: Int = 3,
        overtimeEnabled: Bool = true,
        autoStartEnabled: Bool = false
    ) -> AppSettings {
        AppSettings(
            focusDuration: focusDuration, shortBreakDuration: shortBreakDuration,
            longBreakDuration: longBreakDuration, focusesBeforeLongBreak: focusesBeforeLongBreak,
            overtimeEnabled: overtimeEnabled, autoStartEnabled: autoStartEnabled
        )
    }

    @Test("committing a duration change with a focus running: no transition, no emit, running segment unaffected (AC-06)")
    func committingDurationDuringFocusDoesNotTransition() {
        let clock = TestClock()
        let sut = SessionController(clock: clock)
        sut.start(focusDuration: .seconds(1500), title: nil)

        sut.applyCommittedSettings(makeCommitted(focusDuration: .seconds(3000)))

        // The running segment is exactly as it was — still .focus, still 1500 remaining.
        #expect(sut.state == .focus(remaining: .seconds(1500)))
        #expect(sut.hasPendingSegmentRhythmChange, "AC-06: the change must be stated as applying from the next segment")
        #expect(!sut.hasPendingAutoStartChange)
    }

    /// Selects one of `hasPendingSegmentRhythmChange`'s five OR'd disjuncts, so the test below can
    /// isolate each one against a baseline matching EVERYTHING ELSE the started segment actually
    /// latched (review round 16, stage-1 traceability): the test this replaces,
    /// `committingThresholdOrOvertimeFlagsNextSegment`, committed `makeCommitted(focusesBeforeLongBreak:
    /// 4, overtimeEnabled: false)` — but `makeCommitted`'s OWN defaults for focusDuration (3000),
    /// shortBreakDuration (600), and longBreakDuration (1800) ALL differ from what `sut.start(...)`
    /// actually latched via `mvpDefaults` (1500/300/900), and `focusesBeforeLongBreak: 4` is
    /// IDENTICAL to `mvpDefaults`' own 4 — so that test's pass was fully explained by the
    /// focus/short-break/long-break disjuncts alone; threshold never genuinely changed, and
    /// deleting BOTH the threshold and overtime disjuncts from the OR expression would still leave
    /// it green. `SettingsViewTests.RhythmField` established this exact isolation technique for the
    /// UI-side render tests; this mirrors it for the engine-side flag itself.
    enum SessionRhythmField: CaseIterable {
        case focusDuration, shortBreakDuration, longBreakDuration, focusesBeforeLongBreak, overtimeEnabled

        /// Matches exactly what `sut.start(focusDuration: .seconds(1500), title: nil)` latches —
        /// `SessionController.start`'s un-seeded fallback (`base = ... ?? .mvpDefaults(...)`) keeps
        /// every field but the passed-in focus duration at `AppSettings.mvpDefaults`' own values.
        static let baseline = AppSettings(
            focusDuration: .seconds(1500), shortBreakDuration: .seconds(300),
            longBreakDuration: .seconds(900), focusesBeforeLongBreak: 4,
            overtimeEnabled: true, autoStartEnabled: false
        )

        /// The baseline with ONLY this one field changed — a pass can only be explained by THIS
        /// field's own disjunct, never a neighbor's.
        var changed: AppSettings {
            let b = Self.baseline
            switch self {
            case .focusDuration:
                return AppSettings(
                    focusDuration: .seconds(3000), shortBreakDuration: b.shortBreakDuration,
                    longBreakDuration: b.longBreakDuration, focusesBeforeLongBreak: b.focusesBeforeLongBreak,
                    overtimeEnabled: b.overtimeEnabled, autoStartEnabled: b.autoStartEnabled
                )
            case .shortBreakDuration:
                return AppSettings(
                    focusDuration: b.focusDuration, shortBreakDuration: .seconds(600),
                    longBreakDuration: b.longBreakDuration, focusesBeforeLongBreak: b.focusesBeforeLongBreak,
                    overtimeEnabled: b.overtimeEnabled, autoStartEnabled: b.autoStartEnabled
                )
            case .longBreakDuration:
                return AppSettings(
                    focusDuration: b.focusDuration, shortBreakDuration: b.shortBreakDuration,
                    longBreakDuration: .seconds(1800), focusesBeforeLongBreak: b.focusesBeforeLongBreak,
                    overtimeEnabled: b.overtimeEnabled, autoStartEnabled: b.autoStartEnabled
                )
            case .focusesBeforeLongBreak:
                return AppSettings(
                    focusDuration: b.focusDuration, shortBreakDuration: b.shortBreakDuration,
                    longBreakDuration: b.longBreakDuration, focusesBeforeLongBreak: 6,
                    overtimeEnabled: b.overtimeEnabled, autoStartEnabled: b.autoStartEnabled
                )
            case .overtimeEnabled:
                return AppSettings(
                    focusDuration: b.focusDuration, shortBreakDuration: b.shortBreakDuration,
                    longBreakDuration: b.longBreakDuration, focusesBeforeLongBreak: b.focusesBeforeLongBreak,
                    overtimeEnabled: false, autoStartEnabled: b.autoStartEnabled
                )
            }
        }
    }

    @Test(
        "committing a change to ANY ONE of the five rhythm fields flags the next-segment note — not just focus/short-break, which happened to be the only two a shared fixture ever isolated (AC-06, review round 16)",
        arguments: SessionRhythmField.allCases
    )
    func committingAnySingleFieldFlagsNextSegment(_ field: SessionRhythmField) {
        let clock = TestClock()
        let sut = SessionController(clock: clock)
        sut.start(focusDuration: .seconds(1500), title: nil)
        #expect(!sut.hasPendingSegmentRhythmChange, "sanity: nothing has changed yet")

        sut.applyCommittedSettings(field.changed)

        #expect(
            sut.hasPendingSegmentRhythmChange,
            "committing a change to ONLY \(field) — every other field left matching what the segment actually latched — must still flag the next-segment note; a mutation deleting this field's own disjunct would leave this false"
        )
    }

    /// Hardens `SessionRhythmField.baseline`'s own claim (review round 17, test-adequacy): both
    /// `committingAnySingleFieldFlagsNextSegment` above and its staged sibling below rest on
    /// `baseline` genuinely matching what `sut.start(focusDuration: .seconds(1500), title: nil)`
    /// latches via `AppSettings.mvpDefaults`'s fallback — previously asserted only indirectly, by
    /// the NEIGHBORING `committingIdenticalSettingsRaisesNoNote` test happening to commit the same
    /// numbers. Committing `baseline` itself here and requiring NO note is the direct claim.
    @Test("SessionRhythmField.baseline matches what start() actually latches — the isolation the sibling tests above depend on")
    func sessionRhythmFieldBaselineMatchesWhatStartLatches() {
        let clock = TestClock()
        let sut = SessionController(clock: clock)
        sut.start(focusDuration: SessionRhythmField.baseline.focusDuration, title: nil)

        sut.applyCommittedSettings(SessionRhythmField.baseline)

        #expect(
            !sut.hasPendingSegmentRhythmChange,
            "baseline must be IDENTICAL to what start() latched — if it drifts, every isolated single-field test above would silently gain a second, unintended disjunct"
        )
    }

    /// The STAGED sibling of the test above, for `hasPendingSegmentRhythmChange(against:)` — the
    /// settings window's live-preview variant, compared against `lastAppliedSettings` rather than
    /// what the segment latched (review round 17, stage-1: mutation-confirmed the same class of
    /// gap round 16 fixed on the COMMITTED variant, unfixed here — deleting the
    /// `longBreakDuration`/`focusesBeforeLongBreak`/`overtimeEnabled` disjuncts together left the
    /// whole app bundle green, since every existing caller of this method drives only
    /// `focusDuration` or `shortBreakDuration`). With a focus running, an Engineer who edits Long
    /// break, the long-break threshold, or Overtime in the OPEN settings window got no
    /// "applies from your next focus or break" note at all until closing and reopening the window
    /// — exactly the live-preview gap this method's own doc says it exists to close. Reuses
    /// `SessionRhythmField`'s existing baseline/changed machinery unchanged: `applyCommittedSettings`
    /// makes `lastAppliedSettings` (the comparison target here) equal the SAME baseline `start()`
    /// would otherwise have latched on its own.
    @Test(
        "staging a change to ANY ONE of the five rhythm fields in an open settings window flags the next-segment note — the STAGED sibling of the test above (AC-06, review round 17)",
        arguments: SessionRhythmField.allCases
    )
    func stagingAnySingleFieldFlagsNextSegment(_ field: SessionRhythmField) {
        let clock = TestClock()
        let sut = SessionController(clock: clock)
        sut.applyCommittedSettings(SessionRhythmField.baseline, isLaunchSeed: true)
        sut.start(focusDuration: SessionRhythmField.baseline.focusDuration, title: nil)
        #expect(
            !sut.hasPendingSegmentRhythmChange(against: SessionRhythmField.baseline),
            "sanity: staging nothing changed must raise no note"
        )

        #expect(
            sut.hasPendingSegmentRhythmChange(against: field.changed),
            "staging a change to ONLY \(field) in the open settings window — every other field left matching what's currently applied — must still flag the live-preview note; a mutation deleting this field's own disjunct would leave this false"
        )
    }

    @Test("committing settings identical to what the running segment already latched raises no note")
    func committingIdenticalSettingsRaisesNoNote() {
        let clock = TestClock()
        let sut = SessionController(clock: clock)
        sut.start(focusDuration: .seconds(1500), title: nil) // mvpDefaults: 5m short, 15m long, 4 threshold, overtime on

        sut.applyCommittedSettings(makeCommitted(
            focusDuration: .seconds(1500), shortBreakDuration: .seconds(300),
            longBreakDuration: .seconds(900), focusesBeforeLongBreak: 4,
            overtimeEnabled: true
        ))

        #expect(!sut.hasPendingSegmentRhythmChange, "nothing the running segment latched actually changed")
    }

    @Test("committing an auto-start change while a session is running names the next boundary, worded distinctly (AC-07)")
    func committingAutoStartFlagsNextBoundaryDistinctly() {
        let clock = TestClock()
        let sut = SessionController(clock: clock)
        sut.start(focusDuration: .seconds(1500), title: nil) // mvpDefaults latched values, below

        let matchingLatched = makeCommitted(
            focusDuration: .seconds(1500), shortBreakDuration: .seconds(300),
            longBreakDuration: .seconds(900), focusesBeforeLongBreak: 4,
            overtimeEnabled: true, autoStartEnabled: false
        )
        sut.applyCommittedSettings(matchingLatched) // baseline, matches mvpDefaults exactly

        sut.applyCommittedSettings(makeCommitted(
            focusDuration: .seconds(1500), shortBreakDuration: .seconds(300),
            longBreakDuration: .seconds(900), focusesBeforeLongBreak: 4,
            overtimeEnabled: true, autoStartEnabled: true // only this flips
        ))

        #expect(sut.hasPendingAutoStartChange, "AC-07: auto-start applies at the next boundary")
        #expect(!sut.hasPendingSegmentRhythmChange, "nothing else changed between the two commits")
    }

    @Test("no session running: committing settings raises neither note")
    func idleCommitRaisesNoNotes() {
        let clock = TestClock()
        let sut = SessionController(clock: clock)

        sut.applyCommittedSettings(makeCommitted())

        #expect(!sut.hasPendingSegmentRhythmChange)
        #expect(!sut.hasPendingAutoStartChange)
    }

    @Test("the completed record reflects the values the segment actually ran on, not a mid-segment commit (AC-06, review 2026-08-22, F5)")
    func completedRecordReflectsValuesActuallyRunOn() {
        let clock = TestClock()
        let sut = SessionController(clock: clock)
        sut.start(focusDuration: .seconds(1500), title: nil) // mvpDefaults: overtime on

        // A commit mid-segment must never retroactively change what the ALREADY-RUNNING segment
        // reports as planned — only what the NEXT one latches.
        sut.applyCommittedSettings(makeCommitted(focusDuration: .seconds(3000)))

        for _ in 0..<1500 { clock.advance(by: .seconds(1)) }
        let recorded = sut.tick() // crosses zero; overtime on (mvpDefaults) enters overtime, not a completion
        #expect(recorded == nil, "overtime-on must not emit yet")
        let overtimeRecord = sut.finishOvertime()

        #expect(
            overtimeRecord?.planned == .seconds(1500),
            "the completed record must reflect the 1500s the segment actually latched at start, not the 3000s committed mid-segment"
        )
    }

    @Test("the next-segment note clears across the convert-to-break boundary too, not only a fresh start (review 2026-08-22, F6)")
    func nextSegmentNoteClearsAcrossConvertToBreak() {
        let clock = TestClock()
        let sut = SessionController(clock: clock)
        sut.start(focusDuration: .seconds(1500), title: nil) // mvpDefaults: overtime on, 5m short break

        sut.applyCommittedSettings(makeCommitted(shortBreakDuration: .seconds(120)))
        #expect(sut.hasPendingSegmentRhythmChange)

        for _ in 0..<1500 { clock.advance(by: .seconds(1)) }
        _ = sut.tick() // crosses zero into overtime (mvpDefaults: overtime on)
        guard case .overtime = sut.state else { Issue.record("expected overtime, got \(sut.state)"); return }
        sut.convertToBreak() // AC-07's other boundary — converts straight into the break, latching the new short-break value

        #expect(
            !sut.hasPendingSegmentRhythmChange,
            "convert-to-break is a boundary too — the note must clear here exactly as it does after a fresh start"
        )
    }

    @Test("the next-boundary note self-clears once auto-start actually chains focus into the next break, not only on a fresh start (review round 2, G1)")
    func nextBoundaryNoteSelfClearsAcrossAutoStartChaining() {
        let clock = TestClock()
        let sut = SessionController(clock: clock)
        // overtimeEnabled: false so the focus completes automatically at zero.
        sut.applyCommittedSettings(makeCommitted(overtimeEnabled: false, autoStartEnabled: false))
        sut.start(focusDuration: .seconds(1500), title: nil)

        sut.applyCommittedSettings(makeCommitted(overtimeEnabled: false, autoStartEnabled: true))
        #expect(sut.hasPendingAutoStartChange, "the note must appear the instant the toggle is committed")

        for _ in 0..<1500 { clock.advance(by: .seconds(1)) }
        _ = sut.tick() // crosses zero; overtime off + auto-start on -> chains straight into the break
        guard case .breakRunning = sut.state else {
            Issue.record("expected auto-start to chain directly into a running break, got \(sut.state)"); return
        }

        #expect(
            !sut.hasPendingAutoStartChange,
            "auto-start just took effect for real (the break started on its own) — the note must clear, not keep claiming a queued change"
        )
    }

    @Test("the next-boundary note self-clears once auto-start chains overtime into the next break via finishOvertime (review round 2, G1)")
    func nextBoundaryNoteSelfClearsAcrossFinishOvertimeChaining() {
        let clock = TestClock()
        let sut = SessionController(clock: clock)
        // overtimeEnabled: true so the focus rolls into overtime instead of completing at zero.
        sut.applyCommittedSettings(makeCommitted(overtimeEnabled: true, autoStartEnabled: false))
        sut.start(focusDuration: .seconds(1500), title: nil)

        for _ in 0..<1500 { clock.advance(by: .seconds(1)) }
        _ = sut.tick() // crosses zero into overtime — NOT an auto-start boundary
        guard case .overtime = sut.state else { Issue.record("expected overtime, got \(sut.state)"); return }

        sut.applyCommittedSettings(makeCommitted(overtimeEnabled: true, autoStartEnabled: true))
        #expect(sut.hasPendingAutoStartChange, "entering overtime must not itself have consulted auto-start")

        _ = sut.finishOvertime() // the real boundary — chains straight into the break
        guard case .breakRunning = sut.state else {
            Issue.record("expected finishOvertime to chain directly into a running break, got \(sut.state)"); return
        }

        #expect(!sut.hasPendingAutoStartChange, "finishOvertime is the boundary that actually reads auto-start — the note must clear here")
    }

    @Test("convertToBreak is explicitly not an auto-start boundary — the pending note must survive it (review round 2, G1)")
    func pendingAutoStartChangeSurvivesConvertToBreak() {
        let clock = TestClock()
        let sut = SessionController(clock: clock)
        sut.applyCommittedSettings(makeCommitted(overtimeEnabled: true, autoStartEnabled: false))
        sut.start(focusDuration: .seconds(1500), title: nil)

        for _ in 0..<1500 { clock.advance(by: .seconds(1)) }
        _ = sut.tick() // into overtime
        sut.applyCommittedSettings(makeCommitted(overtimeEnabled: true, autoStartEnabled: true))
        #expect(sut.hasPendingAutoStartChange)

        sut.convertToBreak() // contract §2.2: bypasses awaitingNext even if auto-start off — never consults the toggle

        #expect(
            sut.hasPendingAutoStartChange,
            "convertToBreak never reads auto-start live (AC-07's explicit non-boundary) — the note must still show pending"
        )
    }

    @Test("ending a focus early rests at awaitingNext with no pending-boundary note — AC-07's third explicit non-boundary, distinct from convertToBreak's (review round 7, R7-7)")
    func endingEarlyRestsWithNoPendingAutoStartNote() {
        let clock = TestClock()
        let sut = SessionController(clock: clock)
        sut.applyCommittedSettings(makeCommitted(autoStartEnabled: false))
        sut.start(focusDuration: .seconds(1500), title: nil)

        sut.applyCommittedSettings(makeCommitted(autoStartEnabled: true))
        #expect(sut.hasPendingAutoStartChange, "sanity: the note is showing while the focus is still running")

        sut.endEarly()

        #expect(sut.state == .awaitingNext(next: .shortBreak), "AC-07: the session rests, waiting for the Engineer")
        // `hasPendingAutoStartChange` gates on `hasActiveSegment` first, so this alone is guaranteed
        // the moment `state` becomes `.awaitingNext` and proves nothing about `refresh()`'s own
        // bookkeeping (review round 8, R8-8: the `!hasActiveSegment → nil` reset this test used to
        // pin was mutation-proven unreachable and deleted). The scenario below continues past a
        // subsequent `startNext()` to actually exercise the reset that DOES matter — round 8's own
        // recorded resolution for this finding, applied in round 9 (R9-4).
        #expect(!sut.hasPendingAutoStartChange)

        // The stored rhythm's auto-start is still `true` from the mid-focus commit above; the ended
        // focus's own (now-stale) baseline was `false`. If the next genuine segment start did not
        // freshly re-baseline against what is currently committed — `refresh()`'s
        // `!wasActive && hasActiveSegment` branch — this would spuriously read as still pending the
        // instant the break opens, even though nothing has changed since.
        sut.startNext()

        #expect(sut.state == .breakRunning(.shortBreak, remaining: .seconds(600)), "sanity: startNext() actually opened the next segment")
        #expect(
            !sut.hasPendingAutoStartChange,
            "a freshly started segment must re-baseline against what's currently committed, not carry forward the ended focus's stale baseline"
        )

        sut.applyCommittedSettings(makeCommitted(autoStartEnabled: false))
        #expect(
            sut.hasPendingAutoStartChange,
            "a genuinely new commit against the new segment's own baseline must still be detected"
        )
    }

    @Test("a launch-seed commit (no live Engineer edit) never raises the AC-06 note by itself (review round 2, G3)")
    func launchSeedAloneRaisesNoPendingSegmentNote() {
        let clock = TestClock()
        let sut = SessionController(clock: clock)
        let oldRhythm = makeCommitted(focusDuration: .seconds(1500))
        sut.applyCommittedSettings(oldRhythm, isLaunchSeed: true)
        sut.start(focusDuration: .seconds(1500), title: nil)

        // Simulate the stored rhythm having changed WHILE the app was closed — restored at the
        // next launch as a seed, not a live edit.
        let newRhythm = makeCommitted(focusDuration: .seconds(3000))
        sut.applyCommittedSettings(newRhythm, isLaunchSeed: true)

        #expect(
            !sut.hasPendingSegmentRhythmChange,
            "nothing the Engineer did THIS run changed — a launch seed restoring a rhythm that changed while closed must not claim a live edit is queued"
        )
    }

    @Test("a live commit after a launch seed still raises the AC-06 note normally (review round 2, G3)")
    func liveCommitAfterLaunchSeedStillRaisesNote() {
        let clock = TestClock()
        let sut = SessionController(clock: clock)
        sut.applyCommittedSettings(makeCommitted(focusDuration: .seconds(1500)), isLaunchSeed: true)
        sut.start(focusDuration: .seconds(1500), title: nil)

        sut.applyCommittedSettings(makeCommitted(focusDuration: .seconds(3000))) // a genuine live edit

        #expect(sut.hasPendingSegmentRhythmChange, "a REAL edit this run must still raise the note")
    }

    @Test("a one-shot override alone raises neither the AC-06 nor the AC-09 note (review round 2, G3)")
    func oneShotOverrideAloneRaisesNoNotes() {
        let clock = TestClock()
        let sut = SessionController(clock: clock)
        let stored = makeCommitted(focusDuration: .seconds(3000))
        sut.applyCommittedSettings(stored, isLaunchSeed: true)

        sut.start(focusDuration: .seconds(600), title: nil) // one-shot override, no edit to the stored rhythm

        #expect(!sut.hasPendingSegmentRhythmChange, "an override is not an edit to the stored rhythm — no AC-06 note owed")
        #expect(
            sut.restoredValuesDiffering(fromStoredRhythm: stored).isEmpty,
            "the override is a deliberate per-focus choice (AC-08), not a sign the stored rhythm changed while closed (AC-09) — it must not appear as a restored difference"
        )
    }

    @Test("a real edit alongside a one-shot override raises AC-06 for the edited field; AC-09 excludes both the overridden focus length and the live-edited field (review round 2, G3; corrected round 6, RD6-A — a live edit this run is AC-06's territory, not AC-09's)")
    func editDuringOneShotOverrideIsolatesEachNote() {
        let clock = TestClock()
        let sut = SessionController(clock: clock)
        let stored = makeCommitted(focusDuration: .seconds(3000), shortBreakDuration: .seconds(300))
        sut.applyCommittedSettings(stored, isLaunchSeed: true)
        sut.start(focusDuration: .seconds(600), title: nil) // one-shot override on focus length only

        let edited = makeCommitted(
            focusDuration: .seconds(3000), shortBreakDuration: .seconds(120) // a genuine edit, unrelated to the override
        )
        sut.applyCommittedSettings(edited)

        #expect(sut.hasPendingSegmentRhythmChange, "the real short-break edit must still raise AC-06")
        #expect(
            sut.restoredValuesDiffering(fromStoredRhythm: edited).isEmpty,
            "the overridden focus length (AC-08) and the live-edited short break (AC-06, this run) are both explained by their own notes — neither is a restored difference (AC-09's Given is an interrupted-and-reopened session, not a live edit)"
        )
    }

    @Test("the staged-preview note does not fire for a field the Engineer never staged, even when a restored-session difference makes it differ from what's running (review round 4, F2)")
    func stagedPreviewNoteIgnoresAnUntouchedFieldEvenAcrossARestoredDifference() {
        let clock = TestClock()
        let sut = SessionController(clock: clock)
        let launchStored = makeCommitted(focusDuration: .seconds(1500))
        sut.applyCommittedSettings(launchStored, isLaunchSeed: true)
        sut.start(focusDuration: .seconds(1500), title: nil)

        // The stored rhythm changed while this segment stayed active (AC-09's restored-difference
        // territory) — `applied.focusDuration` (3000) now differs from what the running segment
        // latched (1500), through no action of the Engineer's.
        let changedStoredRhythm = makeCommitted(focusDuration: .seconds(3000))
        sut.applyCommittedSettings(changedStoredRhythm, isLaunchSeed: true)

        // A fresh settings window loaded straight from the current stored rhythm, staging an edit
        // to a DIFFERENT field only (auto-start has its own separate note, not this one).
        let staged = makeCommitted(
            focusDuration: changedStoredRhythm.focusDuration,
            shortBreakDuration: changedStoredRhythm.shortBreakDuration,
            longBreakDuration: changedStoredRhythm.longBreakDuration,
            focusesBeforeLongBreak: changedStoredRhythm.focusesBeforeLongBreak,
            overtimeEnabled: changedStoredRhythm.overtimeEnabled,
            autoStartEnabled: !changedStoredRhythm.autoStartEnabled
        )

        #expect(
            !sut.hasPendingSegmentRhythmChange(against: staged),
            "focusDuration was never staged this window — only auto-start was — so this note must stay silent even though focusDuration differs from what's running; AC-09's own note already explains that difference"
        )
    }

    @Test("a genuinely staged focus-length edit during a one-shot override still raises the live-preview note (review round 4, F3)")
    func stagedFocusEditDuringOneShotOverrideStillRaisesLiveNote() {
        let clock = TestClock()
        let sut = SessionController(clock: clock)
        let stored = makeCommitted(focusDuration: .seconds(3000))
        sut.applyCommittedSettings(stored, isLaunchSeed: true)
        sut.start(focusDuration: .seconds(600), title: nil) // one-shot override, running at 600s

        // The Engineer stages a genuine edit to Focus in the settings window while the override runs.
        let staged = makeCommitted(
            focusDuration: .seconds(4000), shortBreakDuration: stored.shortBreakDuration,
            longBreakDuration: stored.longBreakDuration, focusesBeforeLongBreak: stored.focusesBeforeLongBreak,
            overtimeEnabled: stored.overtimeEnabled, autoStartEnabled: stored.autoStartEnabled
        )

        #expect(
            sut.hasPendingSegmentRhythmChange(against: staged),
            "a focus-length edit staged THIS window must raise the live note even during an override — the Engineer did stage a change, and it will apply from the next segment"
        )
    }

    @Test("a live commit touching only auto-start does not resurrect an already-explained AC-09 restored difference as a duplicate AC-06 note (review round 5, NEW-2)")
    func liveCommitToAnUnrelatedFieldDoesNotDuplicateARestoredDifference() {
        let clock = TestClock()
        let sut = SessionController(clock: clock)
        let launchStored = makeCommitted(focusDuration: .seconds(1500), autoStartEnabled: false)
        sut.applyCommittedSettings(launchStored, isLaunchSeed: true)
        sut.start(focusDuration: .seconds(1500), title: nil)

        // The stored rhythm changed while this segment stayed active — restored as a launch seed,
        // never a live edit — AC-09's own territory, not AC-06's.
        let changedStoredRhythm = makeCommitted(focusDuration: .seconds(3000), autoStartEnabled: false)
        sut.applyCommittedSettings(changedStoredRhythm, isLaunchSeed: true)
        #expect(
            sut.restoredValuesDiffering(fromStoredRhythm: changedStoredRhythm) == [.focusDuration],
            "sanity: AC-09 must already be reporting the focus-length difference"
        )

        // A LIVE commit that touches ONLY auto-start — genuinely different field, no Engineer edit
        // to focusDuration at all.
        sut.applyCommittedSettings(makeCommitted(focusDuration: .seconds(3000), autoStartEnabled: true))

        #expect(
            !sut.hasPendingSegmentRhythmChange,
            "focusDuration was never live-edited — only auto-start was — so the note must stay silent even though focusDuration still differs from what's running; AC-09's note already explains that difference, and duplicating it here is exactly NEW-2's regression"
        )
        #expect(sut.hasPendingAutoStartChange, "the genuinely-edited auto-start field must still raise its own note")
    }

    @Test("a live commit that round-trips a field back to its original value does not leave a stale pending note for an untouched, already-reported restored difference (round 6, RD6-E)")
    func roundTrippedLiveEditDoesNotResurrectARestoredDifference() {
        let clock = TestClock()
        let sut = SessionController(clock: clock)
        let launchStored = makeCommitted(focusDuration: .seconds(1500), shortBreakDuration: .seconds(300))
        sut.applyCommittedSettings(launchStored, isLaunchSeed: true)
        sut.start(focusDuration: .seconds(1500), title: nil)

        // Stored rhythm changed while this segment stayed active — restored as a launch seed,
        // AC-09's territory, not AC-06's.
        let changedStoredRhythm = makeCommitted(focusDuration: .seconds(3000), shortBreakDuration: .seconds(300))
        sut.applyCommittedSettings(changedStoredRhythm, isLaunchSeed: true)
        #expect(
            sut.restoredValuesDiffering(fromStoredRhythm: changedStoredRhythm) == [.focusDuration],
            "sanity: AC-09 must already be reporting the focus-length difference"
        )

        // The Engineer live-commits short break to a new value, then commits it right back — a
        // genuine per-commit field edit both times (so `liveEditedFieldsThisSegment` is non-empty),
        // but the NET effect leaves shortBreakDuration exactly where it started. A coarser guard
        // that only asks "is the set non-empty" (rather than "does THIS field's value still
        // differ") would wrongly re-run the whole-struct diff and re-report `.focusDuration` as a
        // pending AC-06 edit, duplicating AC-09's already-standing note.
        sut.applyCommittedSettings(makeCommitted(focusDuration: .seconds(3000), shortBreakDuration: .seconds(600)))
        sut.applyCommittedSettings(makeCommitted(focusDuration: .seconds(3000), shortBreakDuration: .seconds(300)))

        #expect(
            !sut.hasPendingSegmentRhythmChange,
            "shortBreakDuration is back to its committed-and-latched value; focusDuration was never live-edited — only AC-09's already-standing note explains its difference, and this must not duplicate it"
        )
    }

    @Test("a live edit that round-trips back to the segment-start value clears AC-06's note AND restores AC-09's already-standing note for the SAME field (review round 7, R7-1)")
    func roundTrippedEditOnTheAffectedFieldRestoresTheRestoredDifferenceNote() {
        let clock = TestClock()
        let sut = SessionController(clock: clock)
        let launchStored = makeCommitted(focusDuration: .seconds(1500))
        sut.applyCommittedSettings(launchStored, isLaunchSeed: true)
        sut.start(focusDuration: .seconds(1500), title: nil) // latched.focusDuration = 1500s

        // The stored rhythm changed while this segment stayed active — restored as a launch seed,
        // AC-09's territory, not AC-06's.
        let changedStoredRhythm = makeCommitted(focusDuration: .seconds(3000))
        sut.applyCommittedSettings(changedStoredRhythm, isLaunchSeed: true)
        #expect(
            sut.restoredValuesDiffering(fromStoredRhythm: changedStoredRhythm) == [.focusDuration],
            "sanity: AC-09 must already be reporting the focus-length difference"
        )
        #expect(!sut.hasPendingSegmentRhythmChange, "sanity: nothing has been live-edited yet")

        // A genuine live edit to the SAME field AC-09's note is already covering.
        sut.applyCommittedSettings(makeCommitted(focusDuration: .seconds(2400)))
        #expect(
            sut.hasPendingSegmentRhythmChange,
            "a genuine live edit must raise AC-06's note"
        )
        #expect(
            sut.restoredValuesDiffering(fromStoredRhythm: makeCommitted(focusDuration: .seconds(2400))).isEmpty,
            "the field is now AC-06's territory — AC-09 must stay silent about it while the edit is live"
        )

        // The Engineer commits the field right back to the value it held before ANY edit this
        // segment (3000s) — the net effect across the whole segment is zero.
        sut.applyCommittedSettings(changedStoredRhythm)

        #expect(
            !sut.hasPendingSegmentRhythmChange,
            "the round trip nets to zero — nothing is genuinely pending from an Engineer edit any more (round 7, R7-1: membership-based gating left this true forever once touched)"
        )
        #expect(
            sut.restoredValuesDiffering(fromStoredRhythm: changedStoredRhythm) == [.focusDuration],
            "AC-09's note must resume: the field's value is exactly what it was before any edit this segment, still differing from what the running segment latched"
        )
    }

    @Test("a live commit touching only an unrelated field does not clear an EARLIER live edit's still-pending note (review round 5, NEW-2 regression guard)")
    func earlierLiveEditStaysPendingAcrossALaterUnrelatedCommit() {
        let clock = TestClock()
        let sut = SessionController(clock: clock)
        sut.applyCommittedSettings(makeCommitted(focusDuration: .seconds(1500), overtimeEnabled: false), isLaunchSeed: true)
        sut.start(focusDuration: .seconds(1500), title: nil)

        // A genuine live edit to focusDuration.
        sut.applyCommittedSettings(makeCommitted(focusDuration: .seconds(600), overtimeEnabled: false))
        #expect(sut.hasPendingSegmentRhythmChange)

        // A LATER live commit that touches only auto-start, leaving focusDuration exactly as the
        // first commit left it — the earlier, still-unresolved focusDuration edit must not vanish.
        sut.applyCommittedSettings(makeCommitted(focusDuration: .seconds(600), overtimeEnabled: false, autoStartEnabled: true))

        #expect(
            sut.hasPendingSegmentRhythmChange,
            "the earlier focusDuration edit is still genuinely unresolved (the running segment hasn't latched 600s yet) — a later, unrelated commit must not silently clear it"
        )
    }

    @Test("a staged edit that happens to equal a running one-shot override's current length still raises the live-preview note (review round 5, NEW-3)")
    func stagedEditMatchingTheOverrideLatchedLengthStillRaisesTheNote() {
        let clock = TestClock()
        let sut = SessionController(clock: clock)
        let stored = makeCommitted(focusDuration: .seconds(1500)) // 25 min
        sut.applyCommittedSettings(stored, isLaunchSeed: true)
        sut.start(focusDuration: .seconds(1800), title: nil) // a 30-min one-shot override, running

        // The Engineer edits the STORED Focus length to 30 min too — a genuine edit (staged !=
        // applied), which happens to coincide with the override's own latched length.
        let staged = makeCommitted(focusDuration: .seconds(1800))

        #expect(
            sut.hasPendingSegmentRhythmChange(against: staged),
            "the edit is real (staged differs from the currently committed 25 min) — it must still raise the note even though it happens to equal what the override is already running on"
        )
    }

    @Test("an unedited settings window reopened during a one-shot override still previews no note (review round 4, F3 regression guard)")
    func unstagedSettingsDuringOneShotOverrideRaisesNoLiveNote() {
        let clock = TestClock()
        let sut = SessionController(clock: clock)
        let stored = makeCommitted(focusDuration: .seconds(3000))
        sut.applyCommittedSettings(stored, isLaunchSeed: true)
        sut.start(focusDuration: .seconds(600), title: nil) // one-shot override, running at 600s

        // A fresh settings window loaded straight from the current stored rhythm — no edit staged.
        #expect(
            !sut.hasPendingSegmentRhythmChange(against: stored),
            "staged equals applied — nothing was edited this window — so no note is owed even though the override makes it differ from what's running (that's AC-09's territory, not this note's)"
        )
    }

    @Test("the next-segment note clears once the boundary actually crosses and the new segment latches the committed values (review 2026-08-22, F2)")
    func nextSegmentNoteSelfClearsAtTheBoundary() {
        let clock = TestClock()
        let sut = SessionController(clock: clock)
        sut.applyCommittedSettings(makeCommitted(focusDuration: .seconds(1500), overtimeEnabled: false))
        sut.start(focusDuration: .seconds(1500), title: nil)

        sut.applyCommittedSettings(makeCommitted(focusDuration: .seconds(600), overtimeEnabled: false))
        #expect(sut.hasPendingSegmentRhythmChange, "the note must appear the instant a mid-segment commit changes the latched duration")

        // Leave the current (still-1500s) segment and open a fresh focus — the next segment of
        // the cycle — proving the note is gone once it has genuinely latched the 600s commit.
        sut.cancel()
        sut.start(focusDuration: .seconds(600), title: nil)

        #expect(
            !sut.hasPendingSegmentRhythmChange,
            "once the next segment actually latched the committed value, the note must clear on its own — not stay stuck showing a change that already landed"
        )
    }

    @Test("an ordinary tick that crosses no boundary must not clear the AC-07 note (review round 3, H1)")
    func ordinaryTickDoesNotClearPendingAutoStartChange() {
        let clock = TestClock()
        let sut = SessionController(clock: clock)
        sut.applyCommittedSettings(makeCommitted(overtimeEnabled: true, autoStartEnabled: false))
        sut.start(focusDuration: .seconds(1500), title: nil)

        sut.applyCommittedSettings(makeCommitted(overtimeEnabled: true, autoStartEnabled: true))
        #expect(sut.hasPendingAutoStartChange)

        // One second inside the same focus segment — the case does not change, so nothing was
        // "consulted": before H1's fix this alone cleared the note in under a second.
        clock.advance(by: .seconds(1))
        _ = sut.tick()

        #expect(sut.state == .focus(remaining: .seconds(1499)))
        #expect(sut.hasPendingAutoStartChange, "an in-segment tick crossed no boundary — the note must survive it")
    }

    @Test("an ordinary tick within a running break must not clear the AC-07 note either (review round 3, H1)")
    func ordinaryTickWithinBreakDoesNotClearPendingAutoStartChange() {
        let clock = TestClock()
        let sut = SessionController(clock: clock)
        sut.applyCommittedSettings(makeCommitted(overtimeEnabled: false, autoStartEnabled: false))
        sut.start(focusDuration: .seconds(1), title: nil)
        for _ in 0..<1 { clock.advance(by: .seconds(1)) }
        _ = sut.tick() // focus completes; overtime off + auto-start off -> awaitingNext
        sut.startNext() // opens the short break
        guard case .breakRunning = sut.state else { Issue.record("expected a running break, got \(sut.state)"); return }

        sut.applyCommittedSettings(makeCommitted(overtimeEnabled: false, autoStartEnabled: true))
        #expect(sut.hasPendingAutoStartChange)

        clock.advance(by: .seconds(1))
        _ = sut.tick() // still mid-break — case unchanged

        #expect(sut.hasPendingAutoStartChange, "an in-break tick crossed no boundary — the note must survive it")
    }

    @Test("a break running out under auto-start is a genuine boundary — the AC-07 note clears there too (review round 3, H12)")
    func nextBoundaryNoteSelfClearsAcrossBreakCompleting() {
        let clock = TestClock()
        let sut = SessionController(clock: clock)
        sut.applyCommittedSettings(makeCommitted(overtimeEnabled: false, autoStartEnabled: false))
        sut.start(focusDuration: .seconds(1), title: nil)
        clock.advance(by: .seconds(1))
        _ = sut.tick() // focus completes -> awaitingNext
        sut.startNext() // opens the short break (5 minutes, mvpDefaults-shaped via makeCommitted)
        guard case .breakRunning(_, let remaining) = sut.state else {
            Issue.record("expected a running break, got \(sut.state)"); return
        }

        sut.applyCommittedSettings(makeCommitted(overtimeEnabled: false, autoStartEnabled: true))
        #expect(sut.hasPendingAutoStartChange, "the note must appear the instant the toggle is committed")

        for _ in 0..<Int(remaining.components.seconds) { clock.advance(by: .seconds(1)) }
        _ = sut.tick() // the break runs out; auto-start on -> chains straight into the next focus
        guard case .focus = sut.state else {
            Issue.record("expected auto-start to chain the break running out into the next focus, got \(sut.state)"); return
        }

        #expect(!sut.hasPendingAutoStartChange, "the break's boundary genuinely read live auto-start — the note must clear here")
    }

    @Test("pausing mid-segment must not drop the AC-06 note — nothing new was latched (review round 3, H2)")
    func pausingDoesNotDropPendingSegmentRhythmChange() {
        let clock = TestClock()
        let sut = SessionController(clock: clock)
        sut.start(focusDuration: .seconds(1500), title: nil)

        sut.applyCommittedSettings(makeCommitted(shortBreakDuration: .seconds(120)))
        #expect(sut.hasPendingSegmentRhythmChange)

        sut.pause()
        #expect(sut.hasPendingSegmentRhythmChange, "pausing freezes the same segment — the note must survive it")

        sut.resume()
        #expect(sut.hasPendingSegmentRhythmChange, "resuming restores the exact same segment — the note must still be there")
    }

    @Test("a focus rolling into overtime must not drop the AC-06 note — the same segment is still running (review round 3, H2)")
    func overtimeRolloverDoesNotDropPendingSegmentRhythmChange() {
        let clock = TestClock()
        let sut = SessionController(clock: clock)
        sut.applyCommittedSettings(makeCommitted(overtimeEnabled: true))
        sut.start(focusDuration: .seconds(1), title: nil)

        sut.applyCommittedSettings(makeCommitted(shortBreakDuration: .seconds(120), overtimeEnabled: true))
        #expect(sut.hasPendingSegmentRhythmChange)

        clock.advance(by: .seconds(2))
        _ = sut.tick() // crosses zero into overtime — the same focus segment, not a new one
        guard case .overtime = sut.state else { Issue.record("expected overtime, got \(sut.state)"); return }

        #expect(sut.hasPendingSegmentRhythmChange, "entering overtime latches nothing new — the note must survive it")
    }

    @Test("pausing an override segment must not resurrect the AC-09 false note (review round 3, H3)")
    func pausingDuringOneShotOverrideDoesNotResurrectRestoredDifference() {
        let clock = TestClock()
        let sut = SessionController(clock: clock)
        let stored = makeCommitted(focusDuration: .seconds(3000))
        sut.applyCommittedSettings(stored, isLaunchSeed: true)
        sut.start(focusDuration: .seconds(600), title: nil) // one-shot override

        #expect(sut.restoredValuesDiffering(fromStoredRhythm: stored).isEmpty)
        sut.pause()

        #expect(
            sut.restoredValuesDiffering(fromStoredRhythm: stored).isEmpty,
            "pausing the overridden segment must not resurrect the false AC-09 note about its own deliberately-picked length"
        )
    }

    @Test("an override focus rolling into overtime must not resurrect the AC-09 false note (review round 3, H3)")
    func overtimeRolloverDuringOneShotOverrideDoesNotResurrectRestoredDifference() {
        let clock = TestClock()
        let sut = SessionController(clock: clock)
        let stored = makeCommitted(focusDuration: .seconds(3000), overtimeEnabled: true)
        sut.applyCommittedSettings(stored, isLaunchSeed: true)
        sut.start(focusDuration: .seconds(1), title: nil) // one-shot override

        clock.advance(by: .seconds(2))
        _ = sut.tick() // crosses zero into overtime — still the same overridden segment
        guard case .overtime = sut.state else { Issue.record("expected overtime, got \(sut.state)"); return }

        #expect(
            sut.restoredValuesDiffering(fromStoredRhythm: stored).isEmpty,
            "rolling into overtime must not resurrect the false AC-09 note about the overridden focus length"
        )
    }

    @Test("reopening the app is explicitly not an auto-start boundary — restoring an interrupted session never itself chains a new segment (review round 3, H12)")
    func reconcileNeverChainsRegardlessOfAutoStart() {
        let clock = TestClock()
        let sut = SessionController(clock: clock)
        sut.applyCommittedSettings(makeCommitted(autoStartEnabled: true), isLaunchSeed: true)

        // A session interrupted right at the awaitingNext rest point, restored on reopen.
        let restored = makeSnapshot(state: .awaitingNext(next: .shortBreak))
        _ = sut.reconcile(restored)

        #expect(
            sut.state == .awaitingNext(next: .shortBreak),
            "the AC text is explicit: after reopening, the session rests and waits for the Engineer regardless of the toggle — reconcile must never auto-chain into the next segment on its own"
        )
    }
}

/// T10 — which restored-segment values differ from the current stored rhythm (AC-09).
@MainActor
@Suite struct SessionControllerRestoredDifferencesTests {

    private func makeStoredRhythm(
        focusDuration: Duration = .seconds(3000),
        shortBreakDuration: Duration = .seconds(600),
        longBreakDuration: Duration = .seconds(1800),
        focusesBeforeLongBreak: Int = 3,
        overtimeEnabled: Bool = true,
        autoStartEnabled: Bool = false
    ) -> AppSettings {
        AppSettings(
            focusDuration: focusDuration, shortBreakDuration: shortBreakDuration,
            longBreakDuration: longBreakDuration, focusesBeforeLongBreak: focusesBeforeLongBreak,
            overtimeEnabled: overtimeEnabled, autoStartEnabled: autoStartEnabled
        )
    }

    @Test("a restored session's values that match the current stored rhythm exactly report no differences")
    func matchingValuesReportNoDifferences() {
        let clock = TestClock()
        let sut = SessionController(clock: clock)
        // Seeded to match `AppSettings.mvpDefaults`' fixed fields exactly, so `start` below latches
        // an ordinary (non-override) segment (review round 2, G3).
        sut.applyCommittedSettings(
            makeStoredRhythm(
                focusDuration: .seconds(1500), shortBreakDuration: .seconds(300),
                longBreakDuration: .seconds(900), focusesBeforeLongBreak: 4
            ),
            isLaunchSeed: true
        )
        sut.start(focusDuration: .seconds(1500), title: nil) // mvpDefaults latched values

        let stored = makeStoredRhythm(
            focusDuration: .seconds(1500), shortBreakDuration: .seconds(300),
            longBreakDuration: .seconds(900), focusesBeforeLongBreak: 4, overtimeEnabled: true
        )
        #expect(sut.restoredValuesDiffering(fromStoredRhythm: stored).isEmpty)
    }

    @Test("exactly the fields that differ from the stored rhythm are reported, nothing else")
    func exactDifferencesAreReported() {
        let clock = TestClock()
        let sut = SessionController(clock: clock)
        // Seeded first (as a launch-restore, not a live edit) so `start` below latches 1500s as an
        // ordinary segment, not a one-shot override (review round 2, G3) — this test simulates a
        // genuinely restored/interrupted session, not AC-08's override. Matches `mvpDefaults`'
        // fixed fields exactly so `start`'s fallback base isn't itself a mismatch.
        sut.applyCommittedSettings(
            makeStoredRhythm(
                focusDuration: .seconds(1500), shortBreakDuration: .seconds(300),
                longBreakDuration: .seconds(900), focusesBeforeLongBreak: 4
            ),
            isLaunchSeed: true
        )
        sut.start(focusDuration: .seconds(1500), title: nil) // latched: 1500/300/900/4/overtime=true

        // Stored rhythm changed while interrupted: focus duration and threshold moved, the rest stayed.
        let stored = makeStoredRhythm(
            focusDuration: .seconds(3000), shortBreakDuration: .seconds(300),
            longBreakDuration: .seconds(900), focusesBeforeLongBreak: 3, overtimeEnabled: true
        )
        let diffs = sut.restoredValuesDiffering(fromStoredRhythm: stored)
        #expect(diffs == [.focusDuration, .focusesBeforeLongBreak])
    }

    @Test("auto-start is never included, even when it differs — it was never frozen into the interrupted session")
    func autoStartNeverIncluded() {
        let clock = TestClock()
        let sut = SessionController(clock: clock)
        sut.applyCommittedSettings(
            makeStoredRhythm(
                focusDuration: .seconds(1500), shortBreakDuration: .seconds(300),
                longBreakDuration: .seconds(900), focusesBeforeLongBreak: 4
            ),
            isLaunchSeed: true
        )
        sut.start(focusDuration: .seconds(1500), title: nil) // mvpDefaults: autoStart false

        let stored = makeStoredRhythm(
            focusDuration: .seconds(1500), shortBreakDuration: .seconds(300),
            longBreakDuration: .seconds(900), focusesBeforeLongBreak: 4, overtimeEnabled: true,
            autoStartEnabled: true // differs, but must never appear in the result
        )
        #expect(sut.restoredValuesDiffering(fromStoredRhythm: stored).isEmpty)
    }

    @Test("no session active: no differences are ever reported")
    func idleReportsNoDifferences() {
        let clock = TestClock()
        let sut = SessionController(clock: clock)

        #expect(sut.restoredValuesDiffering(fromStoredRhythm: makeStoredRhythm()).isEmpty)
    }

    @Test("a field genuinely live-edited this segment is excluded from restored differences — that's AC-06's territory, not AC-09's (round 6, RD6-A)")
    func liveEditedFieldExcludedFromRestoredDifferences() {
        let clock = TestClock()
        let sut = SessionController(clock: clock)
        // Ordinary segment, not a restore and not an override: launch-seed then start.
        sut.applyCommittedSettings(
            makeStoredRhythm(
                focusDuration: .seconds(1500), shortBreakDuration: .seconds(300),
                longBreakDuration: .seconds(900), focusesBeforeLongBreak: 4
            ),
            isLaunchSeed: true
        )
        sut.start(focusDuration: .seconds(1500), title: nil) // latches shortBreak = 300s

        // The Engineer live-edits the short break THIS run — a genuine AC-06 edit, not a restore.
        let edited = makeStoredRhythm(
            focusDuration: .seconds(1500), shortBreakDuration: .seconds(420),
            longBreakDuration: .seconds(900), focusesBeforeLongBreak: 4
        )
        sut.applyCommittedSettings(edited) // isLaunchSeed: false — a real commit

        // `edited` IS the new stored rhythm — nothing was restored, so AC-09's note must not fire
        // for a field AC-06's note already explains.
        #expect(
            sut.restoredValuesDiffering(fromStoredRhythm: edited).isEmpty,
            "shortBreakDuration was live-edited this segment, not restored — restoredValuesDiffering must exclude it"
        )
    }
}

/// T11 — a one-shot focus-length override stays one-shot (AC-08).
@MainActor
@Suite struct SessionControllerOneShotOverrideTests {

    private func makeStoredRhythm() -> AppSettings {
        AppSettings(
            focusDuration: .seconds(3000), shortBreakDuration: .seconds(600),
            longBreakDuration: .seconds(1800), focusesBeforeLongBreak: 3,
            overtimeEnabled: false, autoStartEnabled: true
        )
    }

    @Test("an overridden length reaches the engine untouched, alongside the stored rhythm's other five values")
    func overrideReachesEngineWithStoredRestOfRhythm() {
        let clock = TestClock()
        let sut = SessionController(clock: clock)
        sut.applyCommittedSettings(makeStoredRhythm()) // seeds the "current rhythm" (T14 does this at launch)

        sut.start(focusDuration: .seconds(600), title: nil) // a one-shot override, shorter than stored

        #expect(sut.state == .focus(remaining: .seconds(600)), "the override itself reaches the engine untouched")
        // overtimeEnabled: false + autoStartEnabled: true (both stored, not mvpDefaults' fixed
        // overtime-on/auto-start-off) means crossing zero completes the focus AND chains straight
        // into a running break — proves the other five values came from the stored rhythm, not
        // mvpDefaults. An exhaustive switch (review round 7, R7-15) — the prior `if case .overtime`
        // negative-only check passed even for a frozen `.focus(remaining:)` that never advanced.
        for _ in 0..<600 { clock.advance(by: .seconds(1)) }
        _ = sut.tick()
        switch sut.state {
        case .breakRunning:
            break // expected: overtime off completes the focus, stored auto-start chains the break
        case .overtime:
            Issue.record("overtimeEnabled: false from the stored rhythm must govern, not mvpDefaults' fixed 'on'")
        default:
            Issue.record("expected the focus to complete into a running break, got \(sut.state)")
        }
    }

    @Test("the completed record for the overridden focus reports the overridden length as planned")
    func completedRecordReportsOverriddenLength() {
        let clock = TestClock()
        let sut = SessionController(clock: clock)
        sut.applyCommittedSettings(makeStoredRhythm())

        sut.start(focusDuration: .seconds(600), title: nil)
        let recorded = sut.endFocus()

        #expect(recorded?.planned == .seconds(600))
    }

    @Test("the stored rhythm's focus duration itself was never rewritten by a one-shot override, so starting it again still works (review round 3, H8: does NOT prove the picker offers it — see PopoverViewTests)")
    func storedFocusDurationSurvivesAnOverrideUnrewritten() {
        let clock = TestClock()
        let sut = SessionController(clock: clock)
        let stored = makeStoredRhythm()
        sut.applyCommittedSettings(stored)

        sut.start(focusDuration: .seconds(600), title: nil) // one-shot override
        sut.cancel() // back to idle, as if that focus ended

        // This only proves `SessionController.start` still accepts the stored duration when CALLED
        // with it directly — it says nothing about whether the picker itself ever offers that
        // value. That question belongs to `PopoverViewTests.popoverPickerOffersStoredFocusDuration`
        // (review round 3, H8): the picker's `quickPicks` used to be a hardcoded `[15, 25, 45, 60]`
        // wholly unrelated to the stored rhythm, and this test's own prior name/comment
        // ("the picker offers the stored duration again") claimed a behavior this line never
        // exercised.
        sut.start(focusDuration: stored.focusDuration, title: nil)
        #expect(sut.state == .focus(remaining: stored.focusDuration))
    }

    @Test("a one-shot override does not leak into the auto-started focus later in the same cycle (review 2026-08-22, F1)")
    func overrideDoesNotLeakIntoAutoStartedFocus() {
        let clock = TestClock()
        let sut = SessionController(clock: clock)
        // overtimeEnabled: false so the focus completes automatically at zero;
        // autoStartEnabled: true so the cycle chains focus → break → focus with no Engineer input.
        let stored = makeStoredRhythm()
        sut.applyCommittedSettings(stored)

        sut.start(focusDuration: .seconds(600), title: nil) // one-shot override, shorter than stored
        for _ in 0..<600 { clock.advance(by: .seconds(1)) }
        _ = sut.tick()
        guard case .breakRunning(_, let breakRemaining) = sut.state else {
            Issue.record("expected the focus to auto-complete into a running break, got \(sut.state)"); return
        }

        for _ in 0..<Int(breakRemaining.components.seconds) { clock.advance(by: .seconds(1)) }
        _ = sut.tick()

        #expect(
            sut.state == .focus(remaining: stored.focusDuration),
            "the cycle's next focus must use the stored duration, not the one-shot override from earlier in the cycle"
        )
    }

    @Test("the un-seeded fallback (before any rhythm has ever been committed) never re-latches the override into a later focus (review round 2, G12; guard added review round 3, H13)")
    func unseededFallbackNeverRelatchesOverrideIntoLaterFocus() {
        let clock = TestClock()
        let sut = SessionController(clock: clock)
        // No `applyCommittedSettings` call at all — `lastAppliedSettings` stays `nil`, exercising
        // the narrow launch-window gap G12 was raised for (production always seeds it first via
        // `wirePersistence`, but a standalone controller — or a future caller — might not).

        sut.start(focusDuration: .seconds(600), title: nil) // a one-shot override
        for _ in 0..<600 { clock.advance(by: .seconds(1)) }
        _ = sut.tick() // mvpDefaults' fixed overtimeEnabled: true — crosses zero into overtime
        guard case .overtime = sut.state else { Issue.record("expected overtime, got \(sut.state)"); return }

        let recorded = sut.finishOvertime() // mvpDefaults' fixed autoStartEnabled: false — rests, waiting
        #expect(recorded?.planned == .seconds(600), "the overridden focus itself must still report its own planned length")
        guard case .awaitingNext(next: .shortBreak) = sut.state else {
            Issue.record("expected awaitingNext(.shortBreak), got \(sut.state)"); return
        }

        sut.startNext() // opens the short break on the fallback's other (mvpDefaults) values
        guard case .breakRunning(_, let breakRemaining) = sut.state else {
            Issue.record("expected a running break, got \(sut.state)"); return
        }
        for _ in 0..<Int(breakRemaining.components.seconds) { clock.advance(by: .seconds(1)) }
        _ = sut.tick()
        guard case .awaitingNext(next: .focus) = sut.state else {
            Issue.record("expected awaitingNext(.focus), got \(sut.state)"); return
        }

        sut.startNext() // the NEXT focus — G12's bug carried the earlier override in here

        #expect(
            sut.state == .focus(remaining: RhythmPreset.deepWork.focusDuration),
            "with no rhythm ever committed, the fallback base must use Deep Work's focus duration for later segments — re-latching the earlier override itself was G12's bug"
        )
    }
}

/// T10 — host-drive integration: drive the real `SessionController` (real engine + injected Clock)
/// across a full session and assert the quality goals the per-task units can't cover alone —
/// cadence (AC-05/06), the overtime indicator (AC-02), the 0-wakeup guarantee (AC-06 / ADR-0002),
/// drive accuracy, and the state-valid action set (AC-04).
@MainActor
@Suite struct HostDriveIntegrationTests {

    private func makeSUT(_ clock: TestClock) -> SessionController {
        SessionController(clock: clock, tickInterval: .milliseconds(20))
    }

    @Test("the title reflects an engine state change within ≤1s of a tick (AC-05/AC-06)")
    func titleTracksStateWithinOneSecond() async throws {
        let clock = TestClock()
        let sut = makeSUT(clock)
        sut.start(focusDuration: .seconds(60), title: nil)
        #expect(TitleFormatter.timeText(for: sut.state) == "01:00")

        clock.advance(by: .seconds(1))
        try await Task.sleep(for: .milliseconds(120))

        #expect(TitleFormatter.timeText(for: sut.state) == "00:59")
    }

    @Test("crossing zero renders the distinct signed overtime indicator (AC-02)")
    func drivenOvertimeShowsSignedIndicator() async throws {
        let clock = TestClock()
        let sut = makeSUT(clock)
        sut.start(focusDuration: .seconds(1), title: nil)

        clock.advance(by: .seconds(3))
        try await Task.sleep(for: .milliseconds(120))

        guard case .overtime = sut.state else { Issue.record("expected overtime, got \(sut.state)"); return }
        #expect(TitleFormatter.timeText(for: sut.state).hasPrefix("+"))
    }

    @Test("no tick fires in any non-counting state — idle, awaitingNext, paused (AC-06, ADR-0002)")
    func zeroWakeupsWhenNotCounting() async throws {
        // idle — never started
        let idleClock = TestClock()
        let idle = makeSUT(idleClock)
        idleClock.advance(by: .seconds(10))
        try await Task.sleep(for: .milliseconds(80))
        #expect(idle.state == .idle)

        // awaitingNext — reached via early end
        let awaitClock = TestClock()
        let awaiting = makeSUT(awaitClock)
        awaiting.start(focusDuration: .seconds(60), title: nil)
        awaiting.endEarly()
        guard case .awaitingNext = awaiting.state else { Issue.record("expected awaitingNext"); return }
        awaitClock.advance(by: .seconds(30))
        try await Task.sleep(for: .milliseconds(80))
        guard case .awaitingNext = awaiting.state else { Issue.record("awaitingNext must not advance"); return }

        // paused — frozen remaining
        let pauseClock = TestClock()
        let paused = makeSUT(pauseClock)
        paused.start(focusDuration: .seconds(60), title: nil)
        paused.pause()
        guard case .paused(let before) = paused.state else { Issue.record("expected paused"); return }
        pauseClock.advance(by: .seconds(30))
        try await Task.sleep(for: .milliseconds(80))
        guard case .paused(let after) = paused.state else { Issue.record("expected still paused"); return }
        #expect(after.remaining == before.remaining)
    }

    @Test("reported time stays within ≤1s of true wall-clock over a driven session")
    func driveAccuracyWithinOneSecond() async throws {
        let clock = TestClock()
        let sut = makeSUT(clock)
        sut.start(focusDuration: .seconds(60), title: nil)

        for _ in 0..<6 {
            clock.advance(by: .seconds(5))          // 30s of wall-clock total
            try await Task.sleep(for: .milliseconds(50))
        }

        guard case .focus(let remaining) = sut.state else { Issue.record("expected focus, got \(sut.state)"); return }
        #expect(abs(Double(remaining.components.seconds) - 30) <= 1)
    }

    @Test("the state-valid action set matches per state across a driven loop (AC-04)")
    func actionSetAcrossDrivenSession() {
        let clock = TestClock()
        let sut = SessionController(clock: clock)
        #expect(sut.validActions == [.start])

        sut.start(focusDuration: .seconds(1), title: nil)
        #expect(sut.validActions == [.pause, .endEarly, .stop])

        clock.advance(by: .seconds(2))
        _ = sut.tick()
        #expect(sut.validActions == [.finishOvertime, .convertToBreak, .stop])

        _ = sut.convertToBreak()
        #expect(sut.validActions == [.pause, .stop])
    }

    // MARK: Loop closure (AC-07) — the focus → overtime → break → next traversal, driven end-to-end.

    @Test("finish overtime records the focus and rests in awaitingNext before the next break (AC-07)")
    func finishOvertimeRestsBeforeNextBreak() {
        let clock = TestClock()
        let sut = SessionController(clock: clock)
        sut.start(focusDuration: .seconds(1), title: "deep-work")
        clock.advance(by: .seconds(2))
        _ = sut.tick()                                       // → overtime
        guard case .overtime = sut.state else { Issue.record("expected overtime, got \(sut.state)"); return }

        let recorded = sut.finishOvertime()

        #expect(sut.state == .awaitingNext(next: .shortBreak))   // rests before the break, auto-start off
        #expect(recorded?.title == "deep-work")                  // the completed focus is emitted
    }

    @Test("start-next from awaitingNext opens the cycle's next segment — the short break (AC-07)")
    func startNextOpensNextSegment() {
        let clock = TestClock()
        let sut = SessionController(clock: clock)
        sut.start(focusDuration: .seconds(1), title: nil)
        clock.advance(by: .seconds(2))
        _ = sut.tick()
        _ = sut.finishOvertime()                             // → awaitingNext(next: .shortBreak)
        guard case .awaitingNext = sut.state else { Issue.record("expected awaitingNext, got \(sut.state)"); return }

        sut.startNext()

        #expect(sut.state == .breakRunning(.shortBreak, remaining: .seconds(300)))
    }
}

/// F2 — the `perform(_:)` dispatch seam. Every popover control (except start) reaches an engine
/// command through this single switch, so a mis-wired case (e.g. `.finishOvertime` → `convertToBreak`)
/// would pass the action-*set* tests untouched. Assert each action's real transition, and that an
/// action invalid for the current state has no effect (AC-04 / AC-07).
@MainActor
@Suite struct ActionDispatchTests {

    private func runningFocus(_ clock: TestClock) -> SessionController {
        let sut = SessionController(clock: clock)
        sut.start(focusDuration: .seconds(60), title: nil)
        return sut
    }

    private func overtime(_ clock: TestClock) -> SessionController {
        let sut = SessionController(clock: clock)
        sut.start(focusDuration: .seconds(1), title: nil)
        clock.advance(by: .seconds(2))
        _ = sut.tick()
        return sut
    }

    @Test("perform(.pause) then perform(.resume) round-trips focus ↔ paused")
    func pauseThenResume() {
        let sut = runningFocus(TestClock())
        sut.perform(.pause)
        guard case .paused = sut.state else { Issue.record("expected paused, got \(sut.state)"); return }
        sut.perform(.resume)
        guard case .focus = sut.state else { Issue.record("expected focus, got \(sut.state)"); return }
    }

    @Test("perform(.endEarly) from a running focus rests in awaitingNext")
    func endEarlyRests() {
        let sut = runningFocus(TestClock())
        sut.perform(.endEarly)
        guard case .awaitingNext = sut.state else { Issue.record("expected awaitingNext, got \(sut.state)"); return }
    }

    @Test("perform(.stop) from a running focus discards to idle")
    func stopDiscards() {
        let sut = runningFocus(TestClock())
        sut.perform(.stop)
        #expect(sut.state == .idle)
    }

    @Test("perform(.finishOvertime) rests; perform(.convertToBreak) opens the break immediately")
    func overtimeCommandsRouteCorrectly() {
        let finish = overtime(TestClock())
        finish.perform(.finishOvertime)
        #expect(finish.state == .awaitingNext(next: .shortBreak))

        let convert = overtime(TestClock())
        convert.perform(.convertToBreak)
        guard case .breakRunning = convert.state else { Issue.record("expected breakRunning, got \(convert.state)"); return }
    }

    @Test("perform(.startNext) from awaitingNext opens the next segment")
    func startNextRoutes() {
        let sut = overtime(TestClock())
        sut.perform(.finishOvertime)                         // → awaitingNext(next: .shortBreak)
        sut.perform(.startNext)
        guard case .breakRunning = sut.state else { Issue.record("expected breakRunning, got \(sut.state)"); return }
    }

    @Test("an action invalid for the current state is a no-op (AC-04)")
    func invalidActionIsNoOp() {
        let sut = runningFocus(TestClock())                  // .focus — start/resume/startNext/finishOvertime all invalid
        let before = sut.state
        sut.perform(.resume)
        sut.perform(.startNext)
        sut.perform(.finishOvertime)
        sut.perform(.convertToBreak)
        #expect(sut.state == before)
    }

    @Test("perform(.start) is a no-op — a focus start needs the picked duration, issued via start(focusDuration:)")
    func startActionIsNoOp() {
        let sut = SessionController(clock: TestClock())      // idle
        sut.perform(.start)
        #expect(sut.state == .idle)
    }
}
