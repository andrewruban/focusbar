import Foundation

@testable import FocusCore

/// Value builders for tests — sensible defaults, per-case overrides. `title` seeds a non-PII
/// literal. `makeSnapshot` supports invalid + future-timestamp variants for the AC-14 / AC-11 cases.

func makeSettings(
    focus: Duration = .seconds(1500),
    shortBreak: Duration = .seconds(300),
    longBreak: Duration = .seconds(900),
    threshold: Int = 4,
    overtime: Bool = false,
    autoStart: Bool = false
) -> AppSettings {
    AppSettings(
        focusDuration: focus,
        shortBreakDuration: shortBreak,
        longBreakDuration: longBreak,
        focusesBeforeLongBreak: threshold,
        overtimeEnabled: overtime,
        autoStartEnabled: autoStart
    )
}

func makeLatched(
    focus: Duration = .seconds(1500),
    shortBreak: Duration = .seconds(300),
    longBreak: Duration = .seconds(900),
    threshold: Int = 4,
    overtime: Bool = false
) -> LatchedSettings {
    LatchedSettings(
        focusDuration: focus,
        shortBreakDuration: shortBreak,
        longBreakDuration: longBreak,
        focusesBeforeLongBreak: threshold,
        overtimeEnabled: overtime
    )
}

func makeCycle(
    segment: SegmentKind = .focus,
    tally: Int = 0,
    position: CyclePosition = .focusPhase
) -> Cycle {
    Cycle(currentSegment: segment, longBreakTally: tally, position: position)
}

func makeSnapshot(
    schemaVersion: Int = 1,
    state: TimerState = .idle,
    latched: LatchedSettings = makeLatched(),
    cycle: Cycle = makeCycle(),
    capturedAt: Instant = Date(timeIntervalSince1970: 1_700_000_000),
    title: String? = nil
) -> Snapshot {
    Snapshot(schemaVersion: schemaVersion, state: state, latched: latched, cycle: cycle, capturedAt: capturedAt, title: title)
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
