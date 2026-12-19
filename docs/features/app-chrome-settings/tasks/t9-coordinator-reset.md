---
id: T9
title: "Give the coordinator the reset: reachability, counts, removal, latch modes and its own first-launch reset"
layer: "app"
deps: ["T1", "T8"]
acs: ["AC-09", "AC-12", "AC-13", "AC-14"]
files_hint: ["App/FocusBar/Session/SessionPersistenceCoordinator.swift", "App/FocusBar/FocusBarApp.swift", "App/FocusBarTests/SessionPersistenceResetTests.swift", "App/FocusBarTests/Support/"]
owner: "Andrii R"
estimate: "L"
status: "done"
---

# T9 — Give the coordinator the reset: reachability, counts, removal, latch modes and its own first-launch reset

## Why

The coordinator is the only path to the store and holds every in-flight write ([adr/0002](../adr/0002-remove-every-stored-kind-in-one-transaction-through-a-reset-port.md), [adr/0003](../adr/0003-reset-in-a-fixed-order-behind-a-session-start-latch.md)).

## What

`canReachStoredData`, `hasFinishedLaunchRestore`, `localDataCounts()`, `removeAllLocalData()`; the three latch modes; `resetToFirstLaunch()` clearing notices, counters and unsaved-name memory and bumping `storeRevision`. The reset port is a required parameter at `AppComposition.makePersistence`; every construction site changes in this commit.

## Definition of Done

- [x] A note save, a task-name retry, a settings commit and a mute write issued while held: replayed after a failure, discarded after a success
- [x] In-flight enrichment writes are drained before removal
- [x] A state change while held writes nothing
- [x] A wake while held realigns after release
- [x] `make vet && make test` green; doc comments in every touched symbol re-read

## Notes

Compile-coupled: the initialiser change breaks every construction site. Match the file's comment density (CLAUDE.md).

## Outcome

- Coordinator surface: `canReachStoredData`, `hasFinishedLaunchRestore`, `localDataCounts()`,
  `beginLocalDataReset()`, `removeAllLocalData()`, `endLocalDataReset(removed:)`,
  `resetToFirstLaunch()`, plus `heldLocalDataResetWriteCount` / `isLocalDataResetWakeDeferred`
  for tests. A coordinator with no port throws `LocalDataResetUnavailable` from both reset calls.
- The three modes: `attach`'s closure suppresses the write (and remembers one is owed);
  `commitSettings` and `performEnrichmentWrite` hold the caller in a FIFO queue; `realignAfterWake`
  defers. A failed removal writes the owed snapshot once, replays the queue in arrival order (new
  writes queue behind it while `.replaying`), then runs the deferred wake; a successful one discards
  the queue (callers get a success, no banner) and drops the wake.
- `removeAllLocalData()` drains the session and wake chains and every in-flight enrichment write
  before the port runs. `drainPendingOperations()`'s doc now names it as a second production caller.
- Compile-coupled: `AppComposition.makePersistence` requires `localDataResetter`; `LaunchStores`
  gained `localData` over the same container; 11 test call sites pass
  `UnavailableLocalDataResetter()`.
- Mutation check (each reverted): removing the enrichment hold, the in-flight drain, the state
  suppression or the wake deferral each turns its test red.
- Carried risk for review: a ⌘Q during the ≤ 2 s removal exits with held writes un-replayed; a
  failed removal at that moment would lose them. Not handled here — the exit path does not know a
  reset is running.
- Gate: app bundle 852 tests, 851 passed, 1 skipped (pre-existing), 0 failed.
