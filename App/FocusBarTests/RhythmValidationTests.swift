import Testing
import FocusCore
import FocusData
@testable import FocusBar

/// T4: AC-03 (duration floor) and AC-04 (threshold floor) — the same floor-only rule applies
/// whether the value is typed by the Engineer or read back from storage (AC-04b), per spec.
@Suite("RhythmDurationValidator")
struct RhythmDurationValidatorTests {

    @Test("a valid fractional-minute duration is accepted, converted to seconds")
    func validFractionalMinutes() {
        #expect(RhythmDurationValidator.validate("0.1") == .valid(.seconds(6)))
        #expect(RhythmDurationValidator.validate("25") == .valid(.seconds(1500)))
    }

    @Test(
        "empty, zero, negative, non-numeric, and non-finite text are all rejected with the one message",
        arguments: ["", "0", "-5", "abc", "nan", "inf"]
    )
    func invalidText(_ text: String) {
        #expect(RhythmDurationValidator.validate(text) == .invalid(RhythmDurationValidator.errorMessage))
    }

    @Test(
        "a subnormal minutes value that underflows to a ZERO Duration is rejected, not silently accepted as a zero-length rhythm (review round 12, R12-5): `minutes > 0` passing on the raw Double does not mean `Duration.seconds(minutes * 60)` is nonzero — Duration's own attosecond-granularity representation rounds a small-enough nonzero value down to `.zero`, and a value the WRITE path accepted would then be rejected as `.corruptedSettings` on the very next launch",
        arguments: ["5e-324", "1e-300", "4.9e-324"]
    )
    func subnormalMinutesRejectedNotAcceptedAsZero(_ text: String) {
        #expect(
            RhythmDurationValidator.validate(text) == .invalid(RhythmDurationValidator.errorMessage),
            "must never accept a value that converts to a ZERO Duration — AC-03 requires a positive length, and a `.zero` result is exactly what the floor-only rule forbids"
        )
    }

    @Test("the floor-rule message states the actual rule in plain language, not just a placeholder string (AC-03, review round 7, R7-12)")
    func errorMessageStatesTheRuleInPlainLanguage() {
        // Comparing against the production constant alone (as `invalidText` above does) cannot
        // catch the constant itself being emptied or genericized — AC-03 requires the copy to
        // "explain in plain language that a positive length is required".
        #expect(!RhythmDurationValidator.errorMessage.isEmpty)
        #expect(
            RhythmDurationValidator.errorMessage.localizedCaseInsensitiveContains("positive"),
            "must name the actual rule (a positive length), matching AC-03's own wording"
        )
    }

    @Test("the overflow-ceiling message states its own distinct reason in plain language, not just a placeholder string (AC-03, review round 7, R7-12)")
    func overflowErrorMessageStatesItsOwnReason() {
        #expect(!RhythmDurationValidator.overflowErrorMessage.isEmpty)
        #expect(
            RhythmDurationValidator.overflowErrorMessage.localizedCaseInsensitiveContains("large")
                || RhythmDurationValidator.overflowErrorMessage.localizedCaseInsensitiveContains("too big"),
            "must name the actual reason (too large to store), never reusing errorMessage's \"positive length\" wording (review round 2, G9)"
        )
    }

    @Test("a duration is never rejected for being too large, short of the crash-safety overflow ceiling (AC-03; review round 2, G9 amends the exception)")
    func noUpperBound() {
        if case .valid = RhythmDurationValidator.validate("100000") {
            // accepted
        } else {
            Issue.record("a large duration must not be rejected")
        }
    }

    @Test("minutes converting to seconds AT OR PAST the shared ceiling are rejected; minutes clearly below it are accepted (review round 8, R8-9)")
    func atOrPastTheCeilingIsRejectedJustBelowIsAccepted() {
        // Hitting the ceiling's EXACT floating-point value through a minutes-typed string is not
        // meaningful to assert — `minutes * 60` round-trips through Double, so the nearest
        // representable value straddles the ceiling by a few ULPs either way depending on the
        // input's own decimal representation. What matters, and what this pins, is the same
        // strict-less-than semantics `SettingsStore.safeDuration`'s sibling test now covers
        // directly in seconds: a value AT OR PAST the ceiling must never be `.valid`.
        let maxSeconds = SettingsStore.maxFiniteSeconds
        let pastMinutes = String((maxSeconds + 1) / 60)
        guard case .invalid(let message) = RhythmDurationValidator.validate(pastMinutes) else {
            Issue.record("a value at or past the ceiling must be rejected")
            return
        }
        #expect(message == RhythmDurationValidator.overflowErrorMessage)

        let belowMinutes = String((maxSeconds - 1000) / 60)
        guard case .valid = RhythmDurationValidator.validate(belowMinutes) else {
            Issue.record("a value clearly below the ceiling must still be accepted")
            return
        }
    }

    @Test("an input past Duration's Int64-seconds overflow ceiling is rejected with a DISTINCT message, not accepted-then-crashing (review 2026-08-22, F11; review round 2, G9)")
    func overflowingMinutesRejectedNotCrashed() {
        // 1e30 minutes reproduced a real trap in `Duration.seconds(_:)` before this guard existed.
        // The message must NOT be `errorMessage` ("a positive length is required") — that claim is
        // untrue of this input, and contradicts `noUpperBound`'s own AC-03 text above (review round
        // 2, G9): a value this large IS positive, it is rejected only for the crash-safety ceiling.
        #expect(RhythmDurationValidator.validate("1e30") == .invalid(RhythmDurationValidator.overflowErrorMessage))
        #expect(RhythmDurationValidator.overflowErrorMessage != RhythmDurationValidator.errorMessage)
    }

    // The `validate(storedSeconds:)` overload these three tests once covered was dead production
    // code — no caller anywhere in the app; the real launch path
    // (`SessionPersistenceCoordinator.loadSettingsAtLaunch`) runs `validate(_ duration: Duration)`
    // below instead, since `SettingsStore` already guards non-finite/out-of-range seconds down to
    // `.zero` before this validator ever runs (T3). Deleted along with the overload (review round
    // 6, RD6-9).
}

@Suite("LongBreakThresholdValidator")
struct LongBreakThresholdValidatorTests {

    @Test("a value of at least one is accepted, with no upper bound")
    func validThreshold() {
        #expect(LongBreakThresholdValidator.validate("1") == .valid(1))
        #expect(LongBreakThresholdValidator.validate("999") == .valid(999))
    }

    @Test(
        "a value below one is blocked naming the rule, not silently clamped",
        arguments: ["0", "-1", "abc", ""]
    )
    func invalidThreshold(_ text: String) {
        #expect(LongBreakThresholdValidator.validate(text) == .invalid(LongBreakThresholdValidator.errorMessage))
    }

    @Test("the threshold message names the actual rule in plain language, not just a placeholder string (AC-04, review round 7, R7-12)")
    func errorMessageNamesTheRule() {
        #expect(!LongBreakThresholdValidator.errorMessage.isEmpty)
        #expect(
            LongBreakThresholdValidator.errorMessage.localizedCaseInsensitiveContains("at least one focus"),
            "AC-04: must name the rule rather than silently clamping — \"at least one focus must precede a long break\""
        )
    }

    @Test("a stored threshold below one is rejected with the same rule (AC-04b)")
    func invalidStoredThreshold() {
        #expect(LongBreakThresholdValidator.validate(stored: 0) == .invalid(LongBreakThresholdValidator.errorMessage))
        #expect(LongBreakThresholdValidator.validate(stored: -3) == .invalid(LongBreakThresholdValidator.errorMessage))
    }

    @Test("a valid stored threshold round-trips")
    func validStoredThreshold() {
        #expect(LongBreakThresholdValidator.validate(stored: 4) == .valid(4))
    }

    @Test("an integer-overflow input is rejected with a DISTINCT message, not the untrue 'at least one' wording — AC-04's own 'no upper bound' claim, mirroring AC-03/G9's overflowErrorMessage (review round 8, R8-6)")
    func overflowingCountRejectedWithDistinctMessage() {
        #expect(LongBreakThresholdValidator.validate("99999999999999999999") == .invalid(LongBreakThresholdValidator.overflowErrorMessage))
        #expect(LongBreakThresholdValidator.overflowErrorMessage != LongBreakThresholdValidator.errorMessage)
    }

    @Test("the overflow message states its own distinct reason in plain language, not just a placeholder string (review round 9, R9-5 — R8-6 added the message but only asserted its distinctness, the same shortcoming R8-5 fixed for notices)")
    func overflowErrorMessageStatesItsOwnReason() {
        #expect(!LongBreakThresholdValidator.overflowErrorMessage.isEmpty)
        #expect(
            LongBreakThresholdValidator.overflowErrorMessage.localizedCaseInsensitiveContains("large"),
            "must name the actual reason (too large to store), never reducible to a placeholder"
        )
    }

    @Test(
        "a finite, in-range NON-INTEGER count is rejected with its OWN message — not 'too large to store' (untrue of e.g. 3.5) and not 'at least one focus' (also untrue, since 3.5 >= 1) — review round 9, R9-3: R8-6's overflow branch mis-fired on exactly this input, the same untrue-message class R8-6 was raised to fix",
        arguments: ["3.5", "1.5", "2.0000001"]
    )
    func nonIntegerCountRejectedWithItsOwnMessage(_ text: String) {
        #expect(LongBreakThresholdValidator.validate(text) == .invalid(LongBreakThresholdValidator.notWholeNumberErrorMessage))
        #expect(LongBreakThresholdValidator.notWholeNumberErrorMessage != LongBreakThresholdValidator.overflowErrorMessage)
        #expect(LongBreakThresholdValidator.notWholeNumberErrorMessage != LongBreakThresholdValidator.errorMessage)
    }

    @Test(
        "a whole number written in a non-Int-parseable spelling is still ACCEPTED, not rejected as 'not a whole number' — review round 10, R10-1: R9-3's own fix mis-fired on exactly this input, the same untrue-message class recurring a fourth time (G9 → R8-6 → R9-3 → R10-1)",
        arguments: [("1e3", 1000), ("3.0", 3), ("4.00", 4), ("1E2", 100)]
    )
    func wholeNumberInScientificOrDecimalNotationIsAccepted(_ text: String, _ expected: Int) {
        #expect(LongBreakThresholdValidator.validate(text) == .valid(expected))
    }

    @Test(
        "a parse that overflows to a non-finite Double is rejected with the OVERFLOW message, not the untrue 'at least one focus' wording — review round 10, R10-1",
        arguments: ["1e309", "1e400"]
    )
    func nonFiniteOverflowRejectedWithOverflowMessage(_ text: String) {
        #expect(LongBreakThresholdValidator.validate(text) == .invalid(LongBreakThresholdValidator.overflowErrorMessage))
    }

    @Test(
        "a NEGATIVE non-finite parse is rejected with the FLOOR message, not the untrue 'too large to store' wording — review round 11, R11-3: R10-1's fix reordered the finiteness check ahead of the sign check specifically to fix POSITIVE overflow (\"1e309\"), and this is the adjacent negative case its own new test didn't cover",
        arguments: ["-1e309", "-1e400", "-inf", "-infinity"]
    )
    func negativeNonFiniteRejectedWithFloorMessage(_ text: String) {
        #expect(
            LongBreakThresholdValidator.validate(text) == .invalid(LongBreakThresholdValidator.errorMessage),
            "a value below one, however it's spelled, is a floor violation — never 'too large', which is untrue of a negative value"
        )
    }

    @Test("the not-a-whole-number message states its own distinct reason in plain language, not just a placeholder string (review round 10, R10 minors — A2: R9-3 added the message but only asserted its distinctness, the shortcoming R9-5 fixed for its sibling in the same commit)")
    func notWholeNumberErrorMessageStatesItsOwnReason() {
        #expect(!LongBreakThresholdValidator.notWholeNumberErrorMessage.isEmpty)
        #expect(
            LongBreakThresholdValidator.notWholeNumberErrorMessage.localizedCaseInsensitiveContains("whole"),
            "must name the actual reason (a whole number is required), never reducible to a placeholder"
        )
    }
}
