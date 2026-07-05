---
id: T10
title: "Implement cycle sequencing: startNext, long-vs-short break selection, auto-start ON chaining"
layer: "app"
deps: ["T7", "T9"]
acs: ["AC-04", "AC-05", "AC-07", "AC-15"]
files_hint: ["Packages/FocusCore/Sources/FocusCore/Engine/TimerEngine.swift"]
owner: "Lib owner (FocusCore)"
estimate: "M"
status: "todo"
---

# T10 — Implement cycle sequencing, startNext and auto-start chaining

## Why

Derives from [spec §5 AC-04/05/07/15](../spec.md), [sad §6 Flow 6/7](../sad.md), and [public-api §2.1/§2.2](../contracts/public-api.md). Depends on the boundary/record path (T7) and the terminal commands (T9) that reach it.

## What

On `TimerEngine`:

- `startNext() throws` — valid from `.awaitingNext`: open the cycle-dictated next segment, latching five settings from live settings. Break-open selects **long** when `longBreakTally ≥ focusesBeforeLongBreak` (resetting the tally to 0) else **short** (AC-04). A focus-open re-applies the positive-duration guard → throws `nonPositiveFocusDuration` and stays `.awaitingNext` (AC-07).
- **Auto-start ON chaining (§2.2 / AC-15):** at a terminal boundary reached by `tick` (focus completes overtime-off) or `finishOvertime` or a break completing, read the **live** `autoStartEnabled`:
  - **off** → settle `.awaitingNext(next:)`;
  - **on** → skip `awaitingNext`, immediately open the next cycle segment counting (re-applying the AC-07 guard on a focus-open — a non-positive resolved duration refuses and rests, no livelock).

`endFocus` and `convertToBreak` are **not** chaining boundaries.

## Definition of Done

- [ ] `startNext` opens a long break once the tally reaches the threshold (and resets it), short otherwise (AC-04/05).
- [ ] A `startNext`/chained focus-open with duration ≤ 0 throws and rests in `.awaitingNext` (AC-07).
- [ ] With auto-start on, a focus-completes-overtime-off boundary and a break-completes boundary chain straight into the next segment counting (AC-15).
- [ ] Lint clean.

## Notes

- The long-vs-short selection is a shared helper T9's `convertToBreak` also calls.
- `reconcile` (T11) **never** applies this chaining — it settles only the snapshot's own segment.
- Same-file lane as T5–T9/T11.
