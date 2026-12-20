---
id: T11
title: "Add LocalDataReset: refusals, confirmation counts, the fixed order and its outcomes"
layer: "app"
deps: ["T3", "T4", "T7", "T9", "T10"]
acs: ["AC-09", "AC-10", "AC-11", "AC-12", "AC-13", "AC-14", "AC-15", "AC-16"]
files_hint: ["App/FocusBar/AppChrome/LocalDataReset.swift", "App/FocusBarTests/LocalDataResetTests.swift", "App/FocusBarTests/LocalDataResetCompletenessTests.swift"]
owner: "Andrii R"
estimate: "L"
status: "done"
---

# T11 — Add LocalDataReset: refusals, confirmation counts, the fixed order and its outcomes

## Why

One owner for the order of ADR-0003 and the re-seed list of ADR-0004.

## What

`LocalDataReset.request()` → refused (session in progress / not reachable / restore unfinished) or a confirmation with counts; `confirm()` → the ADR-0003 order; outcomes: refused, failed (nothing changed), done, done with open at login still on.

## Definition of Done

- [x] Refusals before confirmation for each in-progress state, unreachable data and an unfinished restore
- [x] A session in progress at confirmation refuses; one recorded meanwhile is removed
- [x] Store failure: every row, every preference and open at login unchanged; latch released
- [x] Success: the store empty, FocusBar's preferences equal a fresh install after its first launch, timer idle, default rhythm, Dock off, default format, open at login off
- [x] Login unregister refused: done, with the separate message
- [x] `make vet && make test` green

## Outcome

- `App/FocusBar/AppChrome/LocalDataReset.swift`: `request()` refuses before any confirmation
  (`Refusal.sessionInProgress` / `.storedDataUnreachable` / `.restoreUnfinished`, plus
  `.countsUnreadable` and `.resetInProgress`) or returns `.confirm(LocalDataCounts)`; `confirm()`
  re-checks, takes the start latch and begins the coordinator hold with no `await` in between, then
  runs ADR-0003's order. The re-seed list of ADR-0004 is one non-optional struct,
  `LocalDataReset.FirstLaunchOwners`, so a missing owner is a compile error.
- Open at login is read and, only if not off, turned off through `AppChromeSettingsModel.setOpenAtLogin`,
  after the latch is released; a refusal yields `.doneButOpenAtLoginStillOn` and the reset stands.
- Two cases the task did not name, added by the author: `.countsUnreadable` (the counts the
  confirmation must show could not be read — refuse rather than show wrong numbers) and
  `.resetInProgress` (a second confirmation while one runs).
- Gate: `make vet && make test` exit 0 — app bundle 869 tests, 868 passed, 1 skipped (pre-existing), no test-host restart.
- Tests: `LocalDataResetTests` (11) and `LocalDataResetCompletenessTests` (1). The completeness
  test reads the kinds from `SchemaV4.models` and compares the whole preferences domain with a fresh
  install's after its first launch (the note-prompt boundary established, nothing else).
  `ScriptedLocalDataResetter` gained a removal gate (`armRemovalGate` / `releaseRemoval`).
- All tests passed on the first run, so seven mutations of `LocalDataReset.swift` were run against
  the two suites, and the file restored (`cmp` clean). Each turned at least one test red:
  no preference clear → `resetLeavesNothingBehind`, `confirmingReturnsToFirstLaunch`; no return to
  idle → `confirmingReturnsToFirstLaunch`, `noSessionStartsDuringTheReset`; the return to idle moved
  after the hold ends → `confirmingReturnsToFirstLaunch` (the idle snapshot is written back); no
  form resync → `openSettingsWindowAcrossTheReset`; the latch released at once →
  `noSessionStartsDuringTheReset`; open at login turned off before the removal →
  `failureChangesNothing`, `openAtLoginOffIsNotTouched`; no in-progress check →
  `refusedWhileASessionIsInProgress` and the AC-12 refusal.
