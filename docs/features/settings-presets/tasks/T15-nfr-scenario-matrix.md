---
id: T15
title: "NFR benchmarks + restore-and-rhythm scenario matrix + fault-injection suite"
layer: "tests"
deps: ["T14"]
acs: ["AC-02", "AC-04b", "AC-06", "AC-07", "AC-09", "AC-10", "AC-11"]
files_hint: ["Packages/FocusData/Tests/FocusDataTests/SettingsWriteLatencyBenchmarkTests.swift", "App/FocusBarTests/SettingsRestoreMatrixTests.swift", "App/FocusBarTests/SessionPersistenceCoordinatorTests.swift"]
owner: "Tech Lead"
estimate: "L"
status: "todo"
---

# T15 — NFR benchmarks + restore-and-rhythm scenario matrix + fault-injection suite

## Why

Derives from [spec §6](../spec.md) (latency/launch/migration budgets), [spec §7](../spec.md) (the
100%-pass scenario-matrix KPI), and [sad.md §10](../sad.md) QG-1/QG-2/QG-3 — the measured evidence
this feature's monthly report will need, mirroring `session-persistence`'s own
`RestoreLatencyTests`/crash-injection precedent.

## What

- **Latency benchmarks** (same harness as the Month 2 write benchmark): settings save/load p95
  ≤ 50 ms over ≥ 100 iterations; launch-to-correct-menu-bar-state ≤ 500 ms against a ≥ 1000-record
  seeded store, including store open; a seeded ≥ 1000-record upgrade (`SchemaV1` → `SchemaV2`)
  completing ≤ 2000 ms or reporting the T8 failure notice.
- **Zero-write assertion**: a tick-driven countdown causes zero settings writes.
- **Restore-and-rhythm scenario matrix**: every timer state × interrupted/not × rhythm-changed-while-
  closed combination, 100% pass (spec §7 KPI).
- **Fault injection**: a forced settings-write failure (AC-10), a forced container-open failure
  (AC-11/T8), a forced upgrade-timeout (AC-11/T8), and a seeded corrupt-value read (AC-04b) — each
  asserting its own distinct notice fires and every other notice class stays silent.

## Definition of Done

- [ ] All latency/launch/migration budgets above measured and green (or explicitly reported as a
      failure notice where the budget is legitimately exceeded, per AC-11).
- [ ] Zero-write test passes.
- [ ] Scenario matrix at 100% pass, enumerated explicitly (no sampling).
- [ ] Each of the four fault-injection cases fires exactly its own notice, with every other notice
      class asserted silent in the same test.
- [ ] lint + vet clean; `make vet && make test` green (packages **and** app bundle, per `CLAUDE.md`).

## Notes

This is the evidence base for the feature's monthly report §6/§8 — run against the real app/store,
not mocks, wherever the DoD says "seeded store" or "real (non-mock) store."
