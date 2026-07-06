---
id: T3
title: "Tick loop gated on counting states"
layer: "app"
deps: ["T2"]
acs: ["AC-06", "AC-05"]
files_hint: ["App/FocusBar/Session/SessionController.swift"]
owner: "Tech Lead"
estimate: "S"
status: "todo"
---

# T3 — Tick loop gated on counting states

## Why

Drives the ≤ 1 s cadence while counting and guarantees **0 scheduled wakeups** when not — the top-3 "zero idle cost" NFR, made structural by an async `Task` that is simply absent when not counting ([ADR-0002](../adr/0002-async-task-tick-loop.md), [sad §6 flow 2](../sad.md), [AC-06](../spec.md)). A paused session must show a frozen time that does not tick ([AC-05](../spec.md)).

## What

- Extend `SessionController` (T2) with the async `Task` tick loop:
  - On any transition **into** a counting state (`focus` / `overtime` / `breakRunning`), start a `Task { while !Task.isCancelled { try await Task.sleep(~1s); engine.tick(); republish } }`.
  - On any transition to a non-counting state (`idle` / `paused` / `awaitingNext`), **cancel** the Task and retain none.
  - Centralise the start/cancel decision in one place keyed off the post-command `TimerState` (so every command path re-gates correctly, [sad §6 flow 5](../sad.md)).

## Definition of Done

- [ ] Unit test: in every non-counting state (`idle`, `paused`, `awaitingNext`) no `tick()` fires — advancing the injected `Clock` leaves `state` unchanged (paused stays frozen).
- [ ] Unit test: in a counting state a `tick()` fires within ~1 s and advances `state`.
- [ ] Pausing a running focus cancels the loop (no tick); resuming restarts it.
- [ ] SwiftFormat + SwiftLint clean.

## Notes

- Shares the `SessionController.swift` lane with T2/T4.
- **Hard rule:** no Foundation `Timer` / no retained run-loop source — a live source would leak wakeups and break the 0-wakeup NFR ([ADR-0002](../adr/0002-async-task-tick-loop.md)).
