import Foundation
import SwiftData
import FocusCore
@testable import FocusData

/// Test fixture builders (per data-model.md's "Test fixtures" section) — sensible defaults,
/// per-case overrides, non-PII literals, matching the Packages/FocusCore/Tests convention.

func makeTestStoreContainer() throws -> ModelContainer {
    let config = ModelConfiguration(schema: Schema(versionedSchema: SchemaV4.self), isStoredInMemoryOnly: true)
    return try makeContainer(configurations: config)
}

/// A real on-disk container at `url` — for the cases where in-memory would measure the wrong
/// thing (storage growth, write latency; review round 21, F174).
func makeStoreContainer(at url: URL) throws -> ModelContainer {
    try makeContainer(configurations: ModelConfiguration(
        schema: Schema(versionedSchema: SchemaV4.self), url: url
    ))
}

/// Defence in depth around `ModelContainer` construction. **This lock is not what fixed F29** —
/// measured at 2 crashed runs in 25 with the lock in place, because SwiftData performs the store
/// load outside the initializer, where a lock here cannot reach it. The gate's actual fix is
/// `--no-parallel` in the Makefile's `test-packages` target (0 / 25). Kept as defence in depth for
/// a caller that runs off the serial path — but it is not a single construction point:
/// `ScaffoldSmokeTests` and `WriteLatencyBenchmarkTests` construct `ModelContainer` inline,
/// bypassing both this lock and `makeContainer` (review round 21, F175).
private let containerCreationLock = NSLock()

private func makeContainer(configurations config: ModelConfiguration) throws -> ModelContainer {
    containerCreationLock.lock()
    defer { containerCreationLock.unlock() }
    return try ModelContainer(
        for: Schema(versionedSchema: SchemaV4.self),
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

/// Defaults to the Deep Work preset's numbers (data-model.md "Test fixtures") so most
/// `StoredSettings` tests need no overrides.
func makeStoredSettings(
    focusSeconds: Double = 3000,
    shortBreakSeconds: Double = 600,
    longBreakSeconds: Double = 1800,
    focusesBeforeLongBreak: Int = 3,
    overtimeEnabled: Bool = true,
    autoStartEnabled: Bool = false
) -> StoredSettings {
    StoredSettings(
        focusSeconds: focusSeconds,
        shortBreakSeconds: shortBreakSeconds,
        longBreakSeconds: longBreakSeconds,
        focusesBeforeLongBreak: focusesBeforeLongBreak,
        overtimeEnabled: overtimeEnabled,
        autoStartEnabled: autoStartEnabled
    )
}

/// A `StoredSettings` row with one field deliberately out of range, exercising AC-04b's per-field
/// fallback without hand-crafting a torn file (data-model.md "Test fixtures"; mirrors
/// `makeCorruptSnapshotData()`'s role).
func makeCorruptStoredSettings(focusSeconds: Double = -1) -> StoredSettings {
    makeStoredSettings(focusSeconds: focusSeconds)
}

/// The singleton overtime-as-focus row (today-worklog data-model.md). Defaults to `true`, the
/// value a missing row is read as.
func makeStoredWorklogPreference(overtimeCountsAsFocus: Bool = true) -> StoredWorklogPreference {
    StoredWorklogPreference(overtimeCountsAsFocus: overtimeCountsAsFocus)
}

/// A valid completed-focus row (exact completion by default: actual == planned, no overtime).
/// Seconds are `Double`, as stored. Callers override single fields to build the damaged shapes
/// `StoredFocusSession.asDomainRecord()` rejects (negative actual, overtime that does not add up).
func makeStoredFocusSession(
    id: UUID = UUID(),
    planned: Double = 1500,
    actual: Double = 1500,
    overtime: Double = 0,
    title: String? = "deep-work block",
    completedAt: Date = Date(timeIntervalSince1970: 1_700_000_000)
) -> StoredFocusSession {
    StoredFocusSession(
        id: id,
        plannedSeconds: planned,
        actualSeconds: actual,
        overtimeSeconds: overtime,
        title: title,
        completedAt: completedAt
    )
}

/// An on-disk store holding `total` valid sessions, `today` of them recorded inside
/// `[dayStart, dayStart + 86400)` and the rest before `dayStart`; every second session carries a
/// `StoredSessionNote`. On disk, not in memory, because the callers measure read cost. The caller
/// owns (and removes) the directory containing `url`.
func makeWorklogDayStore(at url: URL, total: Int, today: Int, dayStart: Date) throws -> ModelContainer {
    precondition(today <= total, "today (\(today)) cannot exceed total (\(total))")
    let container = try makeStoreContainer(at: url)
    let context = ModelContext(container)
    for i in 0..<total {
        let id = UUID()
        // Today's rows are spread one minute apart from the start; earlier rows sit before it.
        let completedAt = i < today
            ? dayStart.addingTimeInterval(Double(i) * 60)
            : dayStart.addingTimeInterval(-Double(i - today + 1) * 60)
        context.insert(makeStoredFocusSession(id: id, title: "task \(i)", completedAt: completedAt))
        if i % 2 == 1 {
            context.insert(StoredSessionNote(id: id, noteText: "note \(i)"))
        }
    }
    try context.save()
    return container
}
