---
id: T4
title: "State-valid action set derivation"
layer: "app"
deps: ["T2"]
acs: ["AC-04"]
files_hint: ["App/FocusBar/Session/SessionController.swift"]
owner: "Tech Lead"
estimate: "S"
status: "todo"
---

# T4 — State-valid action set derivation

## Why

The app-side half of the state-validity guard ([AC-04](../spec.md), [sad §8](../sad.md)): the popover must offer **only** the commands valid in the current state, so the whole loop is drivable and no invalid command is ever presented. Backed by the engine's silent no-op contract ([contract §2.1](../../timer-core/contracts/public-api.md)).

## What

- Add a derived `var validActions: Set<SessionAction>` (or equivalent) on `SessionController`, computed from the current `TimerState`:
  - `idle` → start (with the focus picker).
  - `focus` → pause, end-early, stop.
  - `overtime` → finish overtime, convert to break, stop.
  - `breakRunning` → pause, stop.
  - `paused` → resume, stop.
  - `awaitingNext` → start next, stop.
- Map the actions to engine commands, incl. the reconciled edges ([sad §11](../sad.md), [flow 5](../sad.md)): end-early of a **focus** → `endFocus()` (records a partial); stop/end-early of a **break** → `cancel()` (discards to idle).

## Definition of Done

- [ ] Unit test: for each `TimerState` case the derived action set matches the AC-04 table exactly (nothing extra, nothing missing).
- [ ] Unit test: "end early" resolves to `endFocus` for a running focus and to `cancel` for a running break.
- [ ] SwiftFormat + SwiftLint clean.

## Notes

- Shares the `SessionController.swift` lane with T2/T3.
- The engine backstops any stray command as a silent no-op — this task removes the *offering*, not the safety net.
