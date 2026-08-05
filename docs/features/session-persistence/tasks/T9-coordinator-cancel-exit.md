---
id: T9
title: "Coordinator: cancellation write and durable exit flush (flow 4)"
layer: "app"
deps: ["T8"]
acs: ["AC-07"]
files_hint: ["App/FocusBar/Session/SessionPersistenceCoordinator.swift", "App/FocusBar/System/AppLifecycleObserver.swift"]
owner: "Tech Lead"
estimate: "M"
status: "todo"
---

# T9 — Coordinator: cancellation write and durable exit flush (flow 4)

## Why

Derives from [sad.md §6, flow 4](../spec.md) (AC-07 — "at most one live snapshot is ever retained,
and a cancelled or idle state is itself persisted") and
[sad.md §8](../sad.md)'s durability-at-exit row: `applicationWillTerminate` must **await** the final
write's completion before the process may exit — the one place the off-actor write is deliberately
synchronous.

## What

Cancellation is already a state-case transition (idle), so T6's transition-write path already covers
*writing* it — this task proves the **end-to-end invariant**: overwrite the single row, never insert
a second one, and a relaunch reads the idle state back unchanged.

`AppLifecycleObserver.swift` gains the `applicationWillTerminate` hook: call a new
`flushBeforeExit()` on the coordinator and **wait** for it (not fire-and-forget) before returning
control to the OS.

## Definition of Done

- [ ] Integration test: cancelling a running session, then simulating a relaunch, restores idle with
      no resurrected timer — and the store's row count for `StoredLiveSnapshot` is still exactly 1
      throughout (AC-07).
- [ ] Integration test: `flushBeforeExit()` completes before `applicationWillTerminate` returns —
      assert using a deliberately slow store double that the terminate call doesn't return early.
- [ ] lint + vet clean.

## Notes

This is the fix for the risk sad.md §11 named directly: "nothing owns the durable-before-exit
guarantee." After this task, it does.
