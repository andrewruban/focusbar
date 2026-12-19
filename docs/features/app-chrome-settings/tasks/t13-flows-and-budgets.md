---
id: T13
title: "Prove the flows through composition and the spec §6 budgets"
layer: "tests"
deps: ["T12"]
acs: ["AC-04", "AC-05", "AC-06", "AC-07", "AC-08", "AC-09", "AC-12", "AC-17"]
files_hint: ["App/FocusBarTests/AppChromeFlowTests.swift", "App/FocusBarTests/AppChromeBudgetTests.swift"]
owner: "Andrii R"
estimate: "M"
status: "done"
---

# T13 — Prove the flows through composition and the spec §6 budgets

## Why

The per-task gates prove the parts; this proves they are wired.

## What

Flow tests through `AppComposition`; counting doubles around the popover-open path; the presentation switch read back in the test host.

## Definition of Done

- [x] Reset through the composed objects against an on-disk store
- [x] Popover open: 0 extra reads, 0 login queries
- [x] Format change ≤ 1 s; Dock switch applied before return
- [x] `make vet && make test` green; CI green (CI: see the ship PR checks)

## Notes

The Dock appearing and a real login are manual (spec §6) and are reported as such.

## Outcome

- `AppChromeFlowTests` (7), through `AppComposition` with the real `LocalDataStore` port over an
  on-disk store (`makeStoreContainer(url:)` + `makeStores` + `makePersistence`):
  `resetThroughCompositionOnDisk` (every `SchemaV4` kind empty, the status item, the presentation,
  the preferences, the login item and the settings form at first launch, and a new session recorded
  after it), `relaunchAfterResetIsAFirstLaunch` (a second launch over the same file loads the
  first-launch rhythm, no history, no live snapshot), `popoverOpenAddsNoWork` (three pre-open hook
  calls: 0 preference reads, 0 login queries, 0 local-data counts — counting doubles),
  `formatChangeIsImmediate` (the title is on the item with the injected clock unmoved and no
  `await` since the choice), `accessibilityParityThroughTheSection` (one assistive value across the
  three formats in overtime), `dockSwitchAppliedBeforeReturn` (the test host's real activation policy
  read back, restored after), `activationOpensTheWiredSettingsWindow` (AC-06, AC-17 against the wired
  window).
- `AppChromeBudgetTests.resetLatency`: the whole `LocalDataReset.confirm()` on an on-disk store of
  10 000 sessions, 10 000 notes and 500 recent task names, one warm-up then 20 measured — developer
  machine `BENCH app-reset p95_ms=642.8 max_ms=706.8 n=20` (narrow run). The row is closed by the CI
  runner's figure, not this one.
- First run of `accessibilityParityThroughTheSection` failed on a test artifact, not a defect: the
  item follows the state through Observation a hop after the tick, and choosing the format already
  in effect re-syncs nothing, so the first read was the idle value. The test now waits for the item
  to catch up before choosing formats.
- Manual, not run (spec §6): the Dock icon appearing within 1 s, a real login opening FocusBar, the
  approval-needed path, VoiceOver on the real item, and a real notification click with the Dock icon
  shown (T12 outcome).
- Gate: `make vet && make test` exit 0 — app bundle 890 tests, 889 passed, 1 skipped (pre-existing),
  no test-host restart; FocusData `BENCH reset-removal p95_ms=642.2`.
