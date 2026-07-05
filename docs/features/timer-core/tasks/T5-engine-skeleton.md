---
id: T5
title: "Build the TimerEngine skeleton: init(clock:), state, latching, snapshot(), updateSettings, elapsed clamp"
layer: "app"
deps: ["T4"]
acs: ["AC-08", "AC-11"]
files_hint:
  - "Packages/FocusCore/Sources/FocusCore/Engine/TimerEngine.swift"
  - "Packages/FocusCore/Sources/FocusCore/Engine/Transitions.swift"
owner: "Lib owner (FocusCore)"
estimate: "M"
status: "todo"
---

# T5 — Build the TimerEngine skeleton

## Why

Derives from [public-api §2](../contracts/public-api.md) and [ADR-0001](../adr/0001-host-driven-pure-reducer.md) (host-driven pure reducer — holds no `Timer`, schedules no wakeups). This is the shared spine every command task hangs off.

## What

Author `Engine/TimerEngine.swift` (+ helper `Engine/Transitions.swift`):

- `public struct TimerEngine`, `private(set) var state: TimerState` starting `.idle`, `static let currentSchemaVersion = 1`, `init(clock: any Clock)`.
- `snapshot() -> Snapshot` — non-mutating, stamps `capturedAt = clock.now`.
- `updateSettings(_:)` — replaces the held live settings; no transition, no emit.
- The **segment-entry latch helper** — captures the five `LatchedSettings` from live settings when a segment opens.
- The **elapsed helper** in `Transitions.swift` — `elapsed = max(0, clock.now − reference)` (the AC-11 clamp), used identically by `tick` and `reconcile`.
- The **no-op contract scaffold** — a command issued outside its valid states leaves `state` unchanged and emits nothing (ADR-0005).

## Definition of Done

- [ ] A fresh engine reports `.idle` and `currentSchemaVersion == 1`.
- [ ] `snapshot()` stamps `capturedAt` from the injected clock (unit test with `TestClock`).
- [ ] `updateSettings` changes held settings without altering `state`.
- [ ] The elapsed helper clamps a reversed clock to zero (unit test).
- [ ] Lint clean.

## Notes

- **Hard rule:** never call `Date()` — read `clock.now`. Core imports no AppKit/SwiftData.
- Shares `TimerEngine.swift` with T6–T11 → `implement` serializes them into one file-overlap lane; keep this task to the spine only.
