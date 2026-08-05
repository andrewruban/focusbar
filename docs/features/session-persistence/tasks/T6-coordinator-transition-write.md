---
id: T6
title: "Coordinator: transition-write path (flow 2)"
layer: "app"
deps: ["T4"]
acs: ["AC-03", "AC-06b"]
files_hint: ["App/FocusBar/Session/SessionPersistenceCoordinator.swift", "App/FocusBarTests/SessionPersistenceCoordinatorTests.swift"]
owner: "Tech Lead"
estimate: "M"
status: "todo"
---

# T6 — Coordinator: transition-write path (flow 2)

## Why

Derives from [ADR-0004](../adr/0004-detect-writes-in-a-coordinator-that-compares-the-state-case.md)
and [sad.md §6, flow 2](../sad.md): the write-owed decision must compare the **case** of `TimerState`,
never its payload (which changes every tick), and must live outside `SessionController.refresh()` —
the private method every tick already funnels through.

## What

`SessionPersistenceCoordinator.swift` — a new type that:

- Observes state changes reported by `SessionController` (the hook this task defines — a case
  comparison against the last-seen state, plus any `FocusSession?` a command returned).
- On a same-case change with no emitted record: does nothing (0 writes per tick).
- On a case change, or an emitted record, or both: issues exactly one call to `SessionStoring` (via
  T4's protocol — a mock in this task's tests, the real T5 store from T7 onward).

This task covers **only** the counting-loop transition path (flow 2) — restore, wake, cancel, and
failure-counting are later tasks that extend the same type.

## Definition of Done

- [ ] Unit test: a sequence of ticks that stay within one `TimerState` case triggers zero calls to
      the mock store.
- [ ] Unit test: a case-changing tick (e.g. the tick that crosses zero) triggers exactly one store
      call.
- [ ] Unit test: a command that returns a non-nil `FocusSession` (e.g. `finishOvertime()`) triggers
      the combined append+advance call, not a plain transition write.
- [ ] Integration test (real store, from T5, or its in-memory container): a focus that completes
      while the app is running is present in the history after a simulated quit-then-relaunch
      (AC-03).
- [ ] lint + vet clean.

## Notes

Buildable and testable against a **mock** `SessionStoring` conforming to T4's protocol — does not
require T5 to be finished, only started (they can run in parallel). T7 wires the real store in.
