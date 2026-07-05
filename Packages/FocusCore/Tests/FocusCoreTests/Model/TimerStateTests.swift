import Foundation
import Testing

@testable import FocusCore

/// T1 — the observable state value types round-trip through `Codable` for every case,
/// including the `overtime(elapsed:)` and `paused(Paused)` timing payloads (AC-02/05/06/08).
@Suite("TimerState value types")
struct TimerStateTests {

    /// Every `TimerState` case, incl. both break kinds and the two payload-carrying cases.
    static let allStates: [TimerState] = [
        .idle,
        .focus(remaining: .seconds(1500)),
        .overtime(elapsed: .seconds(42)),
        .breakRunning(.shortBreak, remaining: .seconds(300)),
        .breakRunning(.longBreak, remaining: .seconds(900)),
        .paused(Paused(segment: .focus, remaining: .seconds(600))),
        .paused(Paused(segment: .shortBreak, remaining: .seconds(120))),
        .awaitingNext(next: .longBreak),
    ]

    @Test("Codable round-trip preserves every TimerState case", arguments: allStates)
    func timerStateRoundTrips(_ state: TimerState) throws {
        let data = try JSONEncoder().encode(state)
        let decoded = try JSONDecoder().decode(TimerState.self, from: data)
        #expect(decoded == state)
    }

    @Test("Codable round-trip preserves every SegmentKind", arguments: [SegmentKind.focus, .shortBreak, .longBreak])
    func segmentKindRoundTrips(_ kind: SegmentKind) throws {
        let data = try JSONEncoder().encode(kind)
        let decoded = try JSONDecoder().decode(SegmentKind.self, from: data)
        #expect(decoded == kind)
    }

    @Test("Paused round-trips and stays time-invariant in value")
    func pausedRoundTrips() throws {
        let paused = Paused(segment: .longBreak, remaining: .seconds(777))
        let decoded = try JSONDecoder().decode(Paused.self, from: JSONEncoder().encode(paused))
        #expect(decoded == paused)
        #expect(decoded.segment == .longBreak)
        #expect(decoded.remaining == .seconds(777))
    }
}
