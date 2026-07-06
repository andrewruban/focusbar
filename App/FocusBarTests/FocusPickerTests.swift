import Testing
import Foundation
import FocusCore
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

    @Test("empty / zero / negative / non-numeric are blocked with the AC-03 message")
    func rejectsInvalid() {
        for bad in ["", "0", "-5", "abc", "   "] {
            #expect(FocusDurationValidator.validate(bad) == .invalid(FocusDurationValidator.errorMessage))
        }
    }

    @Test("committing invalid input shows the message and issues no start")
    func invalidIssuesNoStart() {
        let model = FocusPickerModel()
        model.customMinutes = "0"
        var started: Duration?
        model.commit { started = $0 }
        #expect(started == nil)
        #expect(model.errorMessage == FocusDurationValidator.errorMessage)
    }

    @Test("committing valid input clears the error and issues exactly one start")
    func validIssuesStart() {
        let model = FocusPickerModel()
        model.customMinutes = "0.1"
        var started: [Duration] = []
        model.commit { started.append($0) }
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
        let model = FocusPickerModel()
        model.errorMessage = FocusDurationValidator.errorMessage   // left over from a prior invalid custom entry
        var started: [Duration] = []
        model.startQuickPick(.seconds(1500)) { started.append($0) }
        #expect(started == [.seconds(1500)])
        #expect(model.errorMessage == nil)
    }
}
