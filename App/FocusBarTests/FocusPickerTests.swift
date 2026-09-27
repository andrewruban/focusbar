import Testing
import Foundation
import FocusCore
import FocusData
@testable import FocusBar

/// T7 — the ephemeral focus-duration picker's input guard (AC-03 / US-04): accept positive
/// (incl. fractional) minutes; block empty / zero / negative / non-numeric with the plain-language
/// message and issue no start.
@MainActor
@Suite struct FocusPickerTests {

    @Test("valid positive minutes (incl. fractional 0.1) yield a start-eligible duration")
    func acceptsPositive() {
        #expect(FocusDurationValidator.validate("25") == .valid(.seconds(1500)))
        #expect(FocusDurationValidator.validate("0.1") == .valid(.seconds(6)))
    }

    @Test("an input past Duration's Int64-seconds overflow ceiling is rejected with a DISTINCT message, not accepted-then-crashing (review round 17, stage-2 — this validator had NO overflow ceiling at all, unlike its own doc's claimed mirror, RhythmDurationValidator, which F11/F22 already added one to)")
    func overflowingMinutesRejectedNotCrashed() {
        // "1e20" reproduced a real trap in `Duration.seconds(_:)` before this guard existed — typed
        // into the popover's "Custom minutes" field and committed, it crashed the app outright. The
        // message must NOT be `errorMessage` — that claim ("a positive focus length is required")
        // is untrue of this input, which IS positive; it is rejected only for the crash-safety
        // ceiling, the same distinction `RhythmDurationValidator`'s own G9 fix already established.
        #expect(FocusDurationValidator.validate("1e20") == .invalid(RhythmDurationValidator.overflowErrorMessage))
        #expect(RhythmDurationValidator.overflowErrorMessage != FocusDurationValidator.errorMessage)
    }

    @Test("minutes converting to seconds AT OR PAST the shared ceiling are rejected; minutes clearly below it are accepted (review round 17)")
    func atOrPastTheCeilingIsRejectedJustBelowIsAccepted() {
        // Mirrors `RhythmValidationTests.atOrPastTheCeilingIsRejectedJustBelowIsAccepted` — the
        // exact ceiling's floating-point value is not meaningful to assert through a minutes-typed
        // string (`minutes * 60` round-trips through `Double`), so this pins the strict-less-than
        // semantics instead: a value at or past the ceiling must never be `.valid`.
        let maxSeconds = SettingsStore.maxFiniteSeconds
        let pastMinutes = String((maxSeconds + 1) / 60)
        guard case .invalid(let message) = FocusDurationValidator.validate(pastMinutes) else {
            Issue.record("a value at or past the ceiling must be rejected")
            return
        }
        #expect(message == RhythmDurationValidator.overflowErrorMessage)

        let belowMinutes = String((maxSeconds - 1000) / 60)
        guard case .valid = FocusDurationValidator.validate(belowMinutes) else {
            Issue.record("a value clearly below the ceiling must still be accepted")
            return
        }
    }

    @Test("empty / zero / negative / non-numeric are blocked with the AC-03 message")
    func rejectsInvalid() {
        for bad in ["", "0", "-5", "abc", "   "] {
            #expect(FocusDurationValidator.validate(bad) == .invalid(FocusDurationValidator.errorMessage))
        }
    }

    @Test("committing invalid input shows the message and issues no start")
    func invalidIssuesNoStart() {
        var started: Duration?
        let model = FocusPickerModel { duration, _ in started = duration }
        model.customMinutes = "0"
        model.commit()
        #expect(started == nil)
        #expect(model.errorMessage == FocusDurationValidator.errorMessage)
    }

    @Test("committing valid input clears the error and issues exactly one start")
    func validIssuesStart() {
        var started: [Duration] = []
        let model = FocusPickerModel { duration, _ in started.append(duration) }
        // An error to clear, left by a prior invalid entry the way the Engineer would hit it
        // (review round 10, R10-F8): without it the `errorMessage == nil` check below held
        // trivially, and deleting `commit()`'s own `errorMessage = nil` (mutation FPM-commitErr)
        // passed the full bundle.
        model.customMinutes = "abc"
        model.commit()
        #expect(started.isEmpty, "sanity: an invalid entry starts nothing")
        #expect(model.errorMessage != nil, "sanity: an invalid entry leaves an error to clear")
        model.customMinutes = "0.1"
        model.commit()
        #expect(started == [.seconds(6)])
        #expect(model.errorMessage == nil)
    }

    @Test("non-finite input (inf / 1e400) is rejected — no Duration trap (§6.1, F3)")
    func rejectsNonFinite() {
        for bad in ["inf", "-inf", "1e400", "Infinity"] {
            #expect(FocusDurationValidator.validate(bad) == .invalid(FocusDurationValidator.errorMessage))
        }
    }

    @Test("a quick-pick start clears any stale validation error (F5)")
    func quickPickClearsStaleError() {
        var started: [Duration] = []
        let model = FocusPickerModel { duration, _ in started.append(duration) }
        model.errorMessage = FocusDurationValidator.errorMessage   // left over from a prior invalid custom entry
        model.startQuickPick(.seconds(1500))
        #expect(started == [.seconds(1500)])
        #expect(model.errorMessage == nil)
    }

    // AC-01's title is supplied by the MODEL, not by the view (review round 8, R8-F3). Each of
    // `FocusPickerView.body`'s three start buttons used to call `onStart($0, model.titleOrNil)`
    // itself; replacing any of them with `nil` passed the full bundle (mutations C-P1, C-P1b,
    // executed round 8), because those buttons do not bridge to a clickable `NSButton` headlessly
    // and every popover-level test injected its own title. Since review round 9 (R9-F9) the model
    // also holds `onStart` itself and the buttons call parameterless actions, so no view closure
    // sees the title at all; these pin that the model fills it in.

    @Test("a valid custom-minutes commit hands the trimmed typed title to onStart (AC-01, R8-F3)")
    func commitHandsTheTitleToOnStart() {
        var started: [(Duration, String?)] = []
        let model = FocusPickerModel { started.append(($0, $1)) }
        model.customMinutes = "25"
        model.title = "  write the report  "
        model.commit()
        #expect(started.count == 1)
        #expect(started.first?.0 == .seconds(1500))
        #expect(started.first?.1 == "write the report")
    }

    @Test("a quick-pick start hands the trimmed typed title to onStart (AC-01, R8-F3)")
    func quickPickHandsTheTitleToOnStart() {
        var started: [(Duration, String?)] = []
        let model = FocusPickerModel { started.append(($0, $1)) }
        model.title = "write the report"
        model.startQuickPick(.seconds(900))
        #expect(started.count == 1)
        #expect(started.first?.0 == .seconds(900))
        #expect(started.first?.1 == "write the report")
    }

    @Test("with no typed title, the start carries nil rather than an empty string (AC-01, R8-F3)")
    func untitledStartCarriesNil() {
        var titles: [String?] = []
        let model = FocusPickerModel { titles.append($1) }
        model.title = "   "
        model.startQuickPick(.seconds(900))
        #expect(titles == [nil])
    }
}
