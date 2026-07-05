import Foundation
import Testing

@testable import FocusCore

/// T2 — the record / input / error value types (AC-07/09/19). Focus on the three-duration
/// non-negative, non-overlapping shape of `FocusSession`, plus Codable round-trips for the
/// serialized inputs.
@Suite("Value types (record / input / error)")
struct ValueTypesTests {

    // MARK: FocusSession — the three-duration invariant (AC-09)

    @Test("Overtime-path session: actual == planned + overtime, all non-negative")
    func focusSessionOvertimeShape() {
        let s = FocusSession(
            id: UUID(),
            planned: .seconds(1500),
            actual: .seconds(1800),
            overtime: .seconds(300),
            title: "deep-work block"
        )
        #expect(s.planned >= .zero)
        #expect(s.actual >= .zero)
        #expect(s.overtime >= .zero)
        #expect(s.actual == s.planned + s.overtime)
    }

    @Test("Early-end session: actual < planned, overtime == 0, all non-negative")
    func focusSessionEarlyEndShape() {
        let s = FocusSession(
            id: UUID(),
            planned: .seconds(1500),
            actual: .seconds(600),
            overtime: .zero,
            title: nil
        )
        #expect(s.overtime == .zero)
        #expect(s.actual < s.planned)
        #expect(s.planned >= .zero && s.actual >= .zero)
    }

    @Test("FocusSession is Identifiable and Codable round-trips")
    func focusSessionRoundTrips() throws {
        let s = FocusSession(id: UUID(), planned: .seconds(1500), actual: .seconds(1500), overtime: .zero, title: "deep-work block")
        let decoded = try JSONDecoder().decode(FocusSession.self, from: JSONEncoder().encode(s))
        #expect(decoded == s)
        #expect(decoded.id == s.id)
    }

    // MARK: Inputs — AppSettings / LatchedSettings / Cycle round-trip

    @Test("AppSettings round-trips all six fields")
    func appSettingsRoundTrips() throws {
        let a = AppSettings(
            focusDuration: .seconds(1500),
            shortBreakDuration: .seconds(300),
            longBreakDuration: .seconds(900),
            focusesBeforeLongBreak: 4,
            overtimeEnabled: true,
            autoStartEnabled: false
        )
        let decoded = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(a))
        #expect(decoded == a)
    }

    @Test("LatchedSettings holds five settings and round-trips")
    func latchedSettingsRoundTrips() throws {
        let l = LatchedSettings(
            focusDuration: .seconds(1500),
            shortBreakDuration: .seconds(300),
            longBreakDuration: .seconds(900),
            focusesBeforeLongBreak: 4,
            overtimeEnabled: false
        )
        let decoded = try JSONDecoder().decode(LatchedSettings.self, from: JSONEncoder().encode(l))
        #expect(decoded == l)
    }

    @Test("Cycle + CyclePosition round-trip", arguments: [CyclePosition.focusPhase, .breakPhase])
    func cycleRoundTrips(_ position: CyclePosition) throws {
        let c = Cycle(currentSegment: .focus, longBreakTally: 2, position: position)
        let decoded = try JSONDecoder().decode(Cycle.self, from: JSONEncoder().encode(c))
        #expect(decoded == c)
    }

    // MARK: Error (AC-07, ADR-0005)

    @Test("TimerError is the single typed error and is Equatable")
    func timerErrorEquatable() {
        let e: TimerError = .nonPositiveFocusDuration
        #expect(e == .nonPositiveFocusDuration)
    }
}
