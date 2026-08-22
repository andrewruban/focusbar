---
id: T9
title: "SessionController: forward settings commits to the live engine + next-segment/next-boundary timing state"
layer: "app"
deps: ["T5"]
acs: ["AC-06", "AC-07"]
files_hint: ["App/FocusBar/Session/SessionController.swift", "App/FocusBar/Settings/SettingsController.swift", "App/FocusBarTests/SessionControllerTests.swift"]
owner: "Tech Lead"
estimate: "M"
status: "todo"
---

# T9 — Forward settings commits to the live engine + timing state

## Why

Derives from [sad.md §6](../sad.md), flow 2 ("rhythm changed while a focus is running") and "Auto-
start toggle changes while a focus is running": the frozen `TimerEngine` already latches 5 of 6
settings and reads `autoStartEnabled` live (`public-api.md` §1.7) — this task's job is only to call
`updateSettings` on commit and surface *when* the change lands, not to reimplement latching.

## What

`SessionController.swift`:

- On a `SettingsController` commit, calls `engine.updateSettings(_:)` with the newly durable
  `AppSettings` — no transition, no emit (already guaranteed by the frozen engine).
- Exposes observable state: while a segment is running and its latched values differ from the
  just-committed rhythm, a "applies from the next segment" flag naming which of the four values
  changed (AC-06).
- Exposes a **separately worded** flag for an auto-start change while running: "applies at the next
  terminal boundary" — sooner than a duration change, never conflated with it (AC-07).

## Definition of Done

- [ ] Unit test: committing a duration/threshold/overtime change while a focus runs calls
      `updateSettings` exactly once, the running segment's remaining time is unaffected, and the
      exposed state names next-segment timing (AC-06).
- [ ] Unit test: committing an auto-start change while running exposes next-terminal-boundary timing,
      with wording asserted distinct from the next-segment case (AC-07).
- [ ] Unit test: ending a focus early, converting to a break, or a relaunch are asserted **not**
      treated as an auto-start boundary (AC-07's explicit non-boundaries).
- [ ] lint + vet clean.

## Notes

Does not touch `Packages/FocusCore/Sources/FocusCore/Engine/` or `Model/` — those are frozen; this
task only calls the existing `updateSettings` entry point and computes UI-facing state around it.
