---
id: T10
title: "Host-drive integration tests with an injected Clock"
layer: "tests"
deps: ["T3", "T4", "T5"]
acs: ["AC-02", "AC-04", "AC-05", "AC-06"]
files_hint: ["App/FocusBarTests/SessionControllerTests.swift"]
owner: "Tech Lead"
estimate: "M"
status: "todo"
---

# T10 — Host-drive integration tests with an injected Clock

## Why

Verifies the quality goals the per-task unit tests can't fully cover on their own: cadence, overtime rendering, the 0-wakeup guarantee, drive accuracy, and the state-valid guard across a driven session ([sad §10 QG-1/QG-2](../sad.md), [spec §6 NFR](../spec.md)).

## What

- `App/FocusBarTests/SessionControllerTests.swift` — Swift Testing suite driving `SessionController` with a **controllable `Clock`**:
  - Title reflects an engine state change within ≤ 1 s of a tick ([AC-05/AC-06](../spec.md)); uses `TitleFormatter` (T5).
  - Crossing into overtime renders the distinct signed indicator ([AC-02](../spec.md)).
  - The tick `Task` is cancelled (no `tick()` fires) in every non-counting state — `idle`, `paused`, `awaitingNext` ([AC-06](../spec.md), QG-2).
  - Reported time stays within ≤ 1 s of true wall-clock over a full driven session (drive accuracy).
  - A paused session shows a frozen time ([AC-05](../spec.md)); the state-valid action set matches per state ([AC-04](../spec.md)).

## Definition of Done

- [ ] All the above assertions pass under `xcodebuild -scheme FocusBar … test`.
- [ ] The 0-wakeup assertion fails if the tick loop is left running in a non-counting state (guards ADR-0002).
- [ ] SwiftFormat + SwiftLint clean.

## Notes

- Starts as soon as T3 (tick loop), T4 (action set), and T5 (formatter) land — parallel with the T6/T8 UI wiring.
- The Activity-Monitor ≤ 1 % CPU spot-check and the ≤ 150 ms popover check are **manual** ([sad §7/§10](../sad.md)), out of scope for this automated suite.
