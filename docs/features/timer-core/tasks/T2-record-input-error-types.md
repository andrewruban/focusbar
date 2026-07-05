---
id: T2
title: "Define record, input and error value types (FocusSession, AppSettings, LatchedSettings, Cycle, TimerError)"
layer: "domain"
deps: []
acs: ["AC-07", "AC-09", "AC-19"]
files_hint:
  - "Packages/FocusCore/Sources/FocusCore/Model/FocusSession.swift"
  - "Packages/FocusCore/Sources/FocusCore/Model/AppSettings.swift"
  - "Packages/FocusCore/Sources/FocusCore/Model/Cycle.swift"
  - "Packages/FocusCore/Sources/FocusCore/Model/TimerError.swift"
owner: "Lib owner (FocusCore)"
estimate: "S"
status: "todo"
---

# T2 — Define record, input and error value types

## Why

Derives from [data-model §Entities](../data-model.md) and [public-api §1.3/§1.5/§1.6/§1.7/§1.8](../contracts/public-api.md); the error model is fixed by [ADR-0005](../adr/0005-illegal-transition-noop-invalid-input-error.md).

## What

Author the emitted, input and error value types (no engine logic):

- `Model/FocusSession.swift` — `{ id: UUID, planned, actual, overtime: Duration, title: String? }`, `Codable + Identifiable`.
- `Model/AppSettings.swift` — the six input params (`autoStartEnabled` present but **not** latched).
- `Model/Cycle.swift` — `LatchedSettings` (the five latched settings), `Cycle` (`currentSegment`, `longBreakTally`, `position`), and `CyclePosition` (`focusPhase`/`breakPhase`).
- `Model/TimerError.swift` — `enum TimerError: Error { case nonPositiveFocusDuration }`.

All `Sendable + Equatable`; the serialized ones additionally `Codable`.

## Definition of Done

- [ ] All types compile with the contract's conformances.
- [ ] A test asserts `FocusSession`'s three durations are three separate, non-negative fields (the AC-09 shape) and that `title` is immutable (`let`).
- [ ] SwiftFormat + SwiftLint clean.

## Notes

- `LatchedSettings` deliberately **omits** `autoStartEnabled` — it is read live, never latched (AC-10b/AC-15).
- `CyclePosition`'s minimal two-phase shape is finding F2 in [api-sync-report](../contracts/api-sync-report.md) — build it as the contract models it.
- Parallel with T1 (disjoint files).
