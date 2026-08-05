import Foundation
import SwiftData
import FocusCore
@testable import FocusData

/// Test fixture builders (per data-model.md's "Test fixtures" section) — sensible defaults,
/// per-case overrides, non-PII literals, matching the Packages/FocusCore/Tests convention.

func makeTestStoreContainer() throws -> ModelContainer {
    let config = ModelConfiguration(schema: Schema(versionedSchema: SchemaV1.self), isStoredInMemoryOnly: true)
    return try ModelContainer(
        for: Schema(versionedSchema: SchemaV1.self),
        migrationPlan: SessionSchemaMigrationPlan.self,
        configurations: config
    )
}

func makeSnapshot(
    schemaVersion: Int = 1,
    state: TimerState = .idle,
    capturedAt: Instant = Date(timeIntervalSince1970: 1_700_000_000),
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
            overtimeEnabled: true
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

func makeCorruptSnapshotData() -> Data {
    Data("not valid json for a Snapshot".utf8)
}
