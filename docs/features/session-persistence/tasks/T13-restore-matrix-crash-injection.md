---
id: T13
title: "Host-drive restore-matrix and crash-injection suite"
layer: "tests"
deps: ["T11"]
acs: ["AC-01", "AC-02", "AC-04", "AC-05", "AC-05b", "AC-06", "AC-06b", "AC-07", "AC-09", "AC-09b", "AC-10"]
files_hint: ["App/FocusBarTests/SessionPersistenceIntegrationTests.swift", "Packages/FocusData/Tests/FocusDataTests/CrashInjectionTests.swift"]
owner: "Tech Lead"
estimate: "L"
status: "todo"
---

# T13 — Host-drive restore-matrix and crash-injection suite

## Why

Derives from [spec §7 KPIs](../spec.md): "100% of restore-matrix scenarios pass (every `TimerState` ×
expired/not × clock-forward/clock-backward/long-sleep)" and "0 duplicates and 0 losses across the
crash-injection test set". This is the feature's acceptance-level proof, sitting above the per-task
unit/integration tests already written in T5–T10 — it exercises the **whole assembled stack** (T11)
the way the Engineer actually experiences it.

## What

Two suites:

1. **Restore matrix** — every `TimerState` case × {expired, not expired} × {clock moved forward,
   clock moved backward, long sleep spanning the deadline} restored via the real `SessionStore` +
   coordinator + an injected controllable `Clock`, asserting the final state matches what
   `engine.reconcile` alone would produce for the same inputs (already tested in `timer-core`) — this
   suite proves the **app-level plumbing** doesn't diverge from the engine's own guarantee.
2. **Crash injection** — simulate a process death at each of the two windows spec §7 names
   explicitly: before the snapshot update (post record-write) and before the record write (post
   snapshot-update) — using a store double that can be told to throw after N operations. Assert 0
   duplicates and 0 losses in both windows.

## Definition of Done

- [ ] Every restore-matrix cell passes (spec §7: 100%).
- [ ] Every crash-injection scenario shows exactly 0 duplicated and 0 lost completed sessions.
- [ ] The suite runs in CI (`xcodebuild test`) — not manual-only.
- [ ] Test count and pass rate recorded for the monthly report evidence (`reports/2026-08/`).
- [ ] lint + vet clean.

## Notes

This is the natural place to also run a **manual** ≥7-day dogfood window before the `v0.2.0` tag
(spec §7's KPI-3) — logged in `reports/2026-08/work-log.md`, not part of this task's automated DoD,
but the automated suite here is what gives the dogfood window something to fall back on if a rare bug
slips past it.
