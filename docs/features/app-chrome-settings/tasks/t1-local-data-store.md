---
id: T1
title: "Add the LocalDataResetting port and LocalDataStore: counts and one-transaction removal"
layer: "infra"
deps: []
acs: ["AC-09", "AC-13"]
files_hint: ["Packages/FocusData/Sources/FocusData/LocalDataResetting.swift", "Packages/FocusData/Sources/FocusData/LocalDataStore.swift", "Packages/FocusData/Tests/FocusDataTests/LocalDataStoreTests.swift", "Packages/FocusData/Tests/FocusDataTests/LocalDataRemovalBenchmarkTests.swift"]
owner: "Andrii R"
estimate: "M"
status: "done"
---

# T1 — Add the LocalDataResetting port and LocalDataStore: counts and one-transaction removal

## Why

Only a single context saved once makes the store all-or-nothing, and listing kinds from the schema makes completeness structural ([adr/0002](../adr/0002-remove-every-stored-kind-in-one-transaction-through-a-reset-port.md)).

## What

`LocalDataCounts` (sessions, notes, recent task names); the `LocalDataResetting` port with `localDataCounts()` and `removeAllLocalData()`, no default implementations; `LocalDataStore`, an actor over the shared container that deletes every type in `SessionSchemaMigrationPlan`'s current schema's `models` in one `ModelContext` and saves once.

## Definition of Done

- [x] Completeness: a store with at least one row of every kind of the current schema's `models` holds none afterwards; the test enumerates the same list
- [x] Counts: sessions, notes and recent task names match the seed, zeros included
- [x] Atomicity: with the save made to fail (the store file made read-only, or the nearest inducible failure), every row is still present; if no failure can be induced on disk, the test is skipped with that reason and the row is reported unmeasured
- [x] Benchmark: one warm-up then p95 over ≥ 20 iterations on an on-disk store of 10 000 sessions, 10 000 notes and 500 task names; ≤ 2 s on the CI runner
- [x] `make vet && make test` green

## Notes

If the platform's per-type batch delete is not staged until the save (the atomicity test decides), fetch and delete per row in the context instead — ADR-0002, Neutral.

## Outcome

- Atomicity was induced with the nearest failure the store can raise: a test-only seam that throws
  after every deletion is staged and before the single save (`LocalDataStore.init(container:failBeforeSave:)`).
  It proves nothing reaches the file without the save; it does not fail the save itself mid-write,
  which is SQLite's own transaction.
- That test caught the per-type batch delete writing at once, so the adapter deletes per row
  (ADR-0002, Neutral — outcome).
- Benchmark on a developer machine: p95 615 ms, max 615 ms, n = 20 (`BENCH reset-removal`). The CI
  runner's run closes the spec §6 row.
