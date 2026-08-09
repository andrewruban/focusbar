import Foundation
import FocusCore

/// The app bundle's one `Snapshot` fixture builder.
///
/// Two divergent copies used to exist — `makeSnapshot` (formerly in
/// `SessionPersistenceCoordinatorTests.swift`, `schemaVersion` hardcoded to the literal `1`) and
/// `makeAppSnapshot` (formerly in `SessionPersistenceWakeSafetyTests.swift`, defaulting to
/// `TimerEngine.currentSchemaVersion`). They agreed only because that constant is currently `1`; the day it changes, every
/// `makeSnapshot` call would have silently crossed into AC-05's version-mismatch branch (review
/// 2026-08-05 round 5, F62). Consolidated here, defaulting to `TimerEngine.currentSchemaVersion`
/// — version-mismatch tests pass the literal explicitly (see
/// `SessionPersistenceCoordinatorTests.swift`'s `schemaVersion: 999`, or the raw `Snapshot(...)`
/// constructions in `SessionPersistenceRestoreMatrixTests.swift` that pin `1` on purpose).
func makeSnapshot(
    schemaVersion: Int = TimerEngine.currentSchemaVersion,
    state: TimerState = .idle,
    capturedAt: Instant = Date(timeIntervalSince1970: 1_700_000_000),
    overtimeEnabled: Bool = true,
    title: String? = nil
) -> Snapshot {
    Snapshot(
        schemaVersion: schemaVersion,
        state: state,
        latched: LatchedSettings(
            focusDuration: .seconds(1500),
            shortBreakDuration: .seconds(300),
            longBreakDuration: .seconds(900),
            focusesBeforeLongBreak: 4,
            overtimeEnabled: overtimeEnabled
        ),
        cycle: Cycle(currentSegment: .focus, longBreakTally: 0, position: .focusPhase),
        capturedAt: capturedAt,
        title: title
    )
}

func makeFocusSession(
    id: UUID = UUID(),
    planned: Duration = .seconds(1500),
    actual: Duration = .seconds(1500),
    overtime: Duration = .zero,
    title: String? = "deep-work block"
) -> FocusSession {
    FocusSession(id: id, planned: planned, actual: actual, overtime: overtime, title: title)
}
