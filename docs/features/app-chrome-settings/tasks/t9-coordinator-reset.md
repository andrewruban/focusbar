---
id: T9
title: "Give the coordinator the reset: reachability, counts, removal, latch modes and its own first-launch reset"
layer: "app"
deps: ["T1", "T8"]
acs: ["AC-09", "AC-12", "AC-13", "AC-14"]
files_hint: ["App/FocusBar/Session/SessionPersistenceCoordinator.swift", "App/FocusBar/FocusBarApp.swift", "App/FocusBarTests/SessionPersistenceResetTests.swift", "App/FocusBarTests/Support/"]
owner: "Andrii R"
estimate: "L"
status: "todo"
---

# T9 — Give the coordinator the reset: reachability, counts, removal, latch modes and its own first-launch reset

## Why

The coordinator is the only path to the store and holds every in-flight write ([adr/0002](../adr/0002-remove-every-stored-kind-in-one-transaction-through-a-reset-port.md), [adr/0003](../adr/0003-reset-in-a-fixed-order-behind-a-session-start-latch.md)).

## What

`canReachStoredData`, `hasFinishedLaunchRestore`, `localDataCounts()`, `removeAllLocalData()`; the three latch modes; `resetToFirstLaunch()` clearing notices, counters and unsaved-name memory and bumping `storeRevision`. The reset port is a required parameter at `AppComposition.makePersistence`; every construction site changes in this commit.

## Definition of Done

- [ ] A note save, a task-name retry, a settings commit and a mute write issued while held: replayed after a failure, discarded after a success
- [ ] In-flight enrichment writes are drained before removal
- [ ] A state change while held writes nothing
- [ ] A wake while held realigns after release
- [ ] `make vet && make test` green; doc comments in every touched symbol re-read

## Notes

Compile-coupled: the initialiser change breaks every construction site. Match the file's comment density (CLAUDE.md).
