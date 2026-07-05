import Foundation
import Testing

@testable import FocusCore

/// T3 — the engine-owned `Snapshot` serializes and deserializes back to an equal value for a
/// representative non-idle state (AC-14 fixes the shape; the validity-gate *logic* is T11).
@Suite("Snapshot value type")
struct SnapshotTests {

    @Test("Serialize → deserialize round-trips a representative non-idle Snapshot")
    func snapshotRoundTrips() throws {
        let snapshot = Snapshot(
            schemaVersion: 1,
            state: .focus(remaining: .seconds(1200)),
            latched: LatchedSettings(
                focusDuration: .seconds(1500),
                shortBreakDuration: .seconds(300),
                longBreakDuration: .seconds(900),
                focusesBeforeLongBreak: 4,
                overtimeEnabled: true
            ),
            cycle: Cycle(currentSegment: .focus, longBreakTally: 2, position: .focusPhase),
            capturedAt: Date(timeIntervalSince1970: 1_700_000_000),
            title: "deep-work block"
        )

        let decoded = try JSONDecoder().decode(Snapshot.self, from: JSONEncoder().encode(snapshot))
        #expect(decoded == snapshot)
        #expect(decoded.capturedAt == snapshot.capturedAt)
        #expect(decoded.title == "deep-work block")
    }
}
