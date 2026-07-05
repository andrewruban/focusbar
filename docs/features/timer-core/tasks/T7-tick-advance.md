---
id: T7
title: "Implement tick advance: countdown, zero-crossing to overtime, overtime-off completion, break completion, backward clamp"
layer: "app"
deps: ["T5"]
acs: ["AC-02", "AC-03", "AC-09", "AC-11", "AC-12"]
files_hint: ["Packages/FocusCore/Sources/FocusCore/Engine/TimerEngine.swift"]
owner: "Lib owner (FocusCore)"
estimate: "L"
status: "todo"
---

# T7 — Implement tick advance

## Why

Derives from [spec §5 AC-02/03/09/11/12](../spec.md), [sad §6 Flow 1/4](../sad.md), and the [public-api §2.1 `tick` row](../contracts/public-api.md). Overtime as a distinct state per [ADR-0002](../adr/0002-overtime-as-distinct-state.md). This is the engine's core advance path and introduces the shared **record-focus** and **tally++** helpers reused by T9–T11.

## What

`tick() -> FocusSession?` — valid from `.focus`/`.overtime`/`.breakRunning`; no-op in `.idle`/`.paused`/`.awaitingNext`. Advance by `clock.now`:

- `.focus` counting down; at `remaining ≤ 0` (zero-crossing) → `.overtime(0)` when `overtimeEnabled`, else **complete the focus**: emit `FocusSession` (`actual = planned`, `overtime = 0`), tally++, settle `.awaitingNext(next: break)` (auto-start-off path; the auto-start-on chain is T10) (AC-02/03).
- `.overtime` counting **up** (no completion from tick — ended only via T9 commands).
- `.breakRunning` at zero → complete the break, **no emit**, `.awaitingNext(next: focus)` (AC-12).
- Backward clock → elapsed clamped ≥ 0 via the T5 helper; remaining never grows, overtime never shrinks (AC-11).

## Definition of Done

- [ ] Countdown reduces `remaining` by the clock delta within ≤ 1 s (AC-02 setup).
- [ ] Zero-crossing with overtime on → `.overtime`; with overtime off → emits `FocusSession` (`actual=planned`), tally++, `.awaitingNext` (AC-02/03/09).
- [ ] Break at zero completes with no emit (AC-12).
- [ ] A reversed clock never grows remaining nor shrinks overtime (AC-11).
- [ ] Lint clean.

## Notes

- Zero boundary is `remaining ≤ 0` (exactly zero counts as reached) — evaluate identically to `reconcile` (T11).
- Same-file lane as T5/T6/T8–T11; the record/tally helpers land here for reuse.
