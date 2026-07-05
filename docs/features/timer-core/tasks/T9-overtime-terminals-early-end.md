---
id: T9
title: "Implement overtime terminals and early end: finishOvertime, convertToBreak, endFocus"
layer: "app"
deps: ["T7"]
acs: ["AC-13", "AC-16", "AC-17", "AC-09"]
files_hint: ["Packages/FocusCore/Sources/FocusCore/Engine/TimerEngine.swift"]
owner: "Lib owner (FocusCore)"
estimate: "M"
status: "todo"
---

# T9 — Implement overtime terminals and early end

## Why

Derives from [spec §5 AC-13/16/17](../spec.md), [sad §6 Flow 4/5](../sad.md), and the [public-api §2.1 rows](../contracts/public-api.md). Reuses the record/tally helpers introduced in T7.

## What

On `TimerEngine`:

- `finishOvertime() -> FocusSession?` — valid from `.overtime`: record the focus (`actual = planned + overtime`), **tally++**, settle `.awaitingNext(next: break)` (or chain when auto-start on — the chain itself is T10) (AC-16).
- `convertToBreak() -> FocusSession?` — valid from `.overtime`: record (as finish), **tally++**, open the break **immediately**, bypassing `awaitingNext` even when auto-start is off (AC-13).
- `endFocus() -> FocusSession?` — valid from `.focus`: record a partial (`actual < planned`, `overtime = 0`), **does NOT** count the tally, settle `.awaitingNext(next: break)`. Not an auto-start boundary — rests even if auto-start on (AC-17).

## Definition of Done

- [ ] `finishOvertime` records `actual = planned + overtime`, tally++, `.awaitingNext` (AC-16/09).
- [ ] `convertToBreak` records, tally++, opens `.breakRunning` immediately regardless of the auto-start flag (AC-13).
- [ ] `endFocus` records `actual < planned, overtime = 0`, tally **unchanged**, `.awaitingNext` (AC-17/09).
- [ ] Lint clean.

## Notes

- The long-vs-short break kind selected when the break opens is decided by the cycle logic in T10 — call into that helper.
- Same-file lane as T5–T8/T10/T11.
