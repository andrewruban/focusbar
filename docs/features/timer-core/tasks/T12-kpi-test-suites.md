---
id: T12
title: "Add the KPI test suites: exhaustive transitions, duration-integrity property/fuzz, reconcile scenarios"
layer: "tests"
deps: ["T10", "T11"]
acs: ["AC-08", "AC-09", "AC-10", "AC-10b", "AC-11"]
files_hint:
  - "Packages/FocusCore/Tests/FocusCoreTests/TransitionSafetyTests.swift"
  - "Packages/FocusCore/Tests/FocusCoreTests/DurationIntegrityTests.swift"
  - "Packages/FocusCore/Tests/FocusCoreTests/ReconcileScenariosTests.swift"
owner: "Lib owner (FocusCore)"
estimate: "M"
status: "todo"
---

# T12 — Add the KPI test suites

## Why

Derives from [spec §7 KPIs](../spec.md) and [sad §10 QG-1/2/3](../sad.md). These are the cross-cutting suites that gate "feature marked done" — beyond the per-task unit tests. Needs all commands (through T10) and `reconcile` (T11) in place.

## What

- **`TransitionSafetyTests.swift`** — exhaustive "every command in every state" matrix: each yields a valid new state or a no-op and **never crashes**; asserts 100% of defined transitions are exercised (QG-2 / §7 transition-coverage KPI).
- **`DurationIntegrityTests.swift`** — a property/fuzz suite over random command+clock sequences asserting **0** recorded `FocusSession`s with negative or overlapping planned/actual/overtime durations, with `actual = planned + overtime` on the overtime path (QG-3 / §7 session-integrity KPI).
- **`ReconcileScenariosTests.swift`** — **≥ 12** relaunch + sleep/wake reconcile scenarios incl. clock-backward and long-sleep, each asserting the deterministic restored state; reconcile purity (identical inputs → identical state) (QG-1 / §7 restore-correctness KPI).

## Definition of Done

- [ ] Transition matrix runs green with 100% of defined transitions exercised and no crash on any command/state pair (AC-08).
- [ ] Property/fuzz suite yields 0 defective duration records over its generated runs (AC-09).
- [ ] ≥ 12 reconcile scenarios (incl. clock-backward + long-sleep) pass; a repeated identical `(snapshot, now)` returns an identical state (AC-10/10b/11).
- [ ] `swift test` green for the `FocusCore` package; lint clean.

## Notes

- Test-only; adds no production code. Build on the T4 `TestClock` + builders.
- These suites are the measurable evidence for the §7 KPIs and §10 quality goals — keep the scenario count and coverage assertions explicit.
