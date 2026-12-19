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
- Carried risk for review, since closed (review 2026-12-19, finding 2): a ⌘Q during the ≤ 2 s
  removal exited with held writes un-replayed, and its exit flush could write the removed session
  back into the emptied store. `AppComposition.terminate` now awaits
  `SessionPersistenceCoordinator.awaitLocalDataResetEnd()` (bounded by the restore timeout), and
  `flushBeforeExit()` writes no snapshot while a reset holds. Tests: `quitWaitsForTheReset`,
  `quitTimeoutWritesNothingWhileHeld`, `flushAfterRemovalWritesNothing`.
- Gate: app bundle 852 tests, 851 passed, 1 skipped (pre-existing), 0 failed.
- Review 2026-12-19, finding 1: a held write is discarded by answering success, so a caller that
  acts on the answer undid the reset in memory — the settings commit applied the replaced rhythm to
  the engine, and the mute and worklog toggles showed values the store no longer held.
  `localDataResetGeneration` advances when a reset removes the data; `AppComposition.settingsCommit`,
  `NotificationSoundSettingsModel.setSoundMuted` and `WorklogSettingsModel.setOvertimeCountsAsFocus`
  skip their follow-up when it moved. Tests: `heldSettingsCommitIsNotAppliedAfterTheReset`,
  `heldToggleIsNotShownAfterTheReset`.
- Review 2026-12-19, finding 8: `wakeDeferredWhileHeld` now asserts the realignment's own effect —
  the snapshot rewritten at the wake's instant — not only the cleared flag.
- Review 2026-12-19 round 2, R2-3: a settings commit already running when the reset begins is
  neither held nor on either chain; it could land after the removal. Settings commits past the hold
  are now counted (`settingsCommitsInFlight`) and `removeAllLocalData()` drains them. Test:
  `inFlightSettingsCommitIsDrainedBeforeTheRemoval` (failed before the fix). R2-5: the
  `terminateFlushTimeout` doc restates the quit bound as the sum of four waits, 20 s.
