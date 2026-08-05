---
id: T10
title: "Coordinator: persistent write-failure counting (flow 6)"
layer: "app"
deps: ["T9"]
acs: ["AC-10"]
files_hint: ["App/FocusBar/Session/SessionPersistenceCoordinator.swift", "App/FocusBarTests/SessionPersistenceCoordinatorTests.swift"]
owner: "Tech Lead"
estimate: "M"
status: "todo"
---

# T10 — Coordinator: persistent write-failure counting (flow 6)

## Why

Derives from [sad.md §6, flow 6](../sad.md) and [sad.md §8](../sad.md) ("the coordinator... counts
consecutive failures across every write path"). This is the task the design-stage critic pass exists
because of: a failure on the restore or wake path must be counted here too, not just the transition
path — which is exactly why T7 and T8 already route everything through this same coordinator.

## What

A `consecutiveFailures` counter on the coordinator, incremented on any thrown error from any
`SessionStoring` call (transition, restore, wake, or exit-flush) and reset to zero on any success.
At exactly 2 consecutive failures: attempt to mark the write-failure notice pending (itself a store
write — best-effort, per [ADR-0005](../adr/0005-persist-pending-notices-in-the-session-store.md); if
that write also fails, degrade to holding the notice in memory for the current session only). The
timer must keep counting correctly in memory throughout — a failed write never propagates into the
engine.

## Definition of Done

- [ ] Unit test: a store double that always throws — after exactly 2 consecutive failed calls, the
      write-failure notice is set; after 1, it is not.
- [ ] Unit test: a failure on the restore path and a failure on the wake path both increment the same
      counter (proving the "every write path" claim, not just transitions).
- [ ] Unit test: a success after 1 failure resets the counter to zero — a subsequent single failure
      does not immediately re-trigger the notice.
- [ ] Unit test: the underlying `TimerState` is unaffected by any number of write failures — the
      engine never sees a persistence error.
- [ ] lint + vet clean.

## Notes

This closes the epic's second Hard Rule. If this task's tests can only be written by adding a second
write path that bypasses the coordinator, that is a design violation — stop and re-check T6–T9 instead
of working around it here.
