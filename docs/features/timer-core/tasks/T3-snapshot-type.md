---
id: T3
title: "Define the engine-owned Snapshot value type + currentSchemaVersion"
layer: "domain"
deps: ["T1", "T2"]
acs: ["AC-14"]
files_hint: ["Packages/FocusCore/Sources/FocusCore/Model/Snapshot.swift"]
owner: "Lib owner (FocusCore)"
estimate: "S"
status: "todo"
---

# T3 — Define the engine-owned Snapshot value type

## Why

Derives from [data-model §Snapshot](../data-model.md) and [public-api §1.4](../contracts/public-api.md); ownership is fixed by [ADR-0004](../adr/0004-engine-owns-snapshot-type.md) (the engine owns `Snapshot`, closing spec §8 OQ3), and its embedded latched settings make `reconcile` pure per [ADR-0003](../adr/0003-embed-latched-settings-in-snapshot.md).

## What

Author `Model/Snapshot.swift`:

- `Snapshot` — `{ schemaVersion: Int, state: TimerState, latched: LatchedSettings, cycle: Cycle, capturedAt: Instant }`, `Sendable + Equatable + Codable`.
- The `capturedAt` field is the `Clock` port's **wall-clock** `Instant` (must survive sleep/relaunch — a monotonic clock would not).

The `currentSchemaVersion` constant lives on `TimerEngine` (T5); this task only fixes `schemaVersion` as a snapshot field.

## Definition of Done

- [ ] `Snapshot` compiles, embedding the T1/T2 types.
- [ ] A serialize → deserialize round-trip test returns a `Snapshot` equal to the original for a representative non-idle state.
- [ ] SwiftFormat + SwiftLint clean.

## Notes

- `Instant`'s concrete type is fixed by `Ports/Clock.swift` (wall-clock `Date` expected). If the port is still a scaffold stub, T4 authors it — coordinate the `Instant` typealias there.
- The validity-gate *logic* over these fields lives in `reconcile` (T11); this task only fixes the shape.
