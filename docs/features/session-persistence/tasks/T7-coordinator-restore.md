---
id: T7
title: "Coordinator: restore-on-launch and damaged-history detection (flows 1 and 5)"
layer: "app"
deps: ["T6", "T5"]
acs: ["AC-01", "AC-04", "AC-05", "AC-05b", "AC-09"]
files_hint: ["App/FocusBar/Session/SessionPersistenceCoordinator.swift", "App/FocusBarTests/SessionPersistenceCoordinatorTests.swift"]
owner: "Tech Lead"
estimate: "L"
status: "todo"
---

# T7 — Coordinator: restore-on-launch and damaged-history detection (flows 1 and 5)

## Why

Derives from [sad.md §6, flows 1 and 5](../sad.md) — both triggered by the same launch entrypoint, so
combined into one task. Flow 1 was the one the design-stage critic caught routing around the
coordinator; this task is where that fix ([commit `817372f`](../../../../)) becomes real code, not
just a corrected diagram.

## What

Extend `SessionPersistenceCoordinator` with a `restore()` entry point, called once at launch:

1. Load the retained live snapshot through the store (T5).
2. If readable: call `engine.reconcile(snapshot)`, apply the result **verbatim** (AC-09 — no
   recomputing, no second-guessing), and if it emits a completed focus, record it and advance the
   snapshot in one call. Queue the restore banner.
3. If unreadable: start idle, queue the unrestorable-state notice. History is untouched.
4. Separately, query the history for decode failures (flow 5): queue the damaged-history notice if
   any are found — independent of the snapshot's own outcome. A snapshot that restores fine and a
   history with damaged rows are not mutually exclusive.

## Definition of Done

- [ ] Integration test (real store): a readable snapshot restores through `reconcile`, and the
      restored `TimerState` matches `reconcile`'s return value exactly — no coordinator-side
      adjustment (AC-09).
- [ ] Integration test: a focus that completed while closed (`reconcile` emits a `FocusSession`) is
      recorded exactly once (AC-04).
- [ ] Integration test: an undecodable snapshot resets to idle, queues the unrestorable-state notice,
      and leaves every existing history row intact (AC-05).
- [ ] Integration test: a history with one damaged row among several queues the damaged-history
      notice while every other row is still counted (AC-05b).
- [ ] All four writes (record, snapshot advance, both notice flags) go through the coordinator — no
      direct `App -> Store` call (the epic's Hard Rule).
- [ ] lint + vet clean.

## Notes

Same file as T6 (`SessionPersistenceCoordinator.swift`) — `implement` serializes these into one lane
via the shared `files_hint`, which is intentional: this is incremental construction of one class, not
two independent changes.
