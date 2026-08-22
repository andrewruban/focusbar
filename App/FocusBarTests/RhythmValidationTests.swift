import Testing
import FocusCore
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

    @Test("a duration is never rejected for being too large")
    func noUpperBound() {
        if case .valid = RhythmDurationValidator.validate("100000") {
            // accepted
        } else {
            Issue.record("a large duration must not be rejected")
        }
    }

    @Test("an input past Duration's Int64-seconds overflow ceiling is rejected, not accepted-then-crashing (review 2026-08-22, F11)")
    func overflowingMinutesRejectedNotCrashed() {
        // 1e30 minutes reproduced a real trap in `Duration.seconds(_:)` before this guard existed.
        #expect(RhythmDurationValidator.validate("1e30") == .invalid(RhythmDurationValidator.errorMessage))
    }

    @Test("a valid stored duration in seconds round-trips")
    func validStoredSeconds() {
        #expect(RhythmDurationValidator.validate(storedSeconds: 1500) == .valid(.seconds(1500)))
    }

    @Test(
        "a non-positive or non-finite stored duration is rejected with the same message as input (AC-04b)",
        arguments: [0, -1, Double.nan, Double.infinity, -Double.infinity]
    )
    func invalidStoredSeconds(_ seconds: Double) {
        #expect(RhythmDurationValidator.validate(storedSeconds: seconds) == .invalid(RhythmDurationValidator.errorMessage))
    }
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

    @Test("a stored threshold below one is rejected with the same rule (AC-04b)")
    func invalidStoredThreshold() {
        #expect(LongBreakThresholdValidator.validate(stored: 0) == .invalid(LongBreakThresholdValidator.errorMessage))
        #expect(LongBreakThresholdValidator.validate(stored: -3) == .invalid(LongBreakThresholdValidator.errorMessage))
    }

    @Test("a valid stored threshold round-trips")
    func validStoredThreshold() {
        #expect(LongBreakThresholdValidator.validate(stored: 4) == .valid(4))
    }
}
