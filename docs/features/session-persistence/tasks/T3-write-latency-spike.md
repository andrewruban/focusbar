---
id: T3
title: "Spike: measure SwiftData single-transaction write latency"
layer: "infra"
deps: ["T2"]
acs: []
files_hint: ["Packages/FocusData/Tests/FocusDataTests/WriteLatencyBenchmarkTests.swift"]
owner: "Tech Lead"
estimate: "S"
status: "todo"
---

# T3 — Spike: measure SwiftData single-transaction write latency

## Why

Derives from [sad.md §11](../sad.md)'s highest-severity risk: the ≤ 50 ms write budget
([spec §6](../spec.md)) was chosen for **transactionality** by
[ADR-0002](../adr/0002-hold-the-live-snapshot-and-the-history-in-one-transactional-store.md), not
measured for speed. If it misses, the documented fallback reopens the identity question ADR-0002
closed — so this must be known **before** T5 builds the store's real API on top of an unproven
assumption, not discovered when T13's integration suite fails.

## What

A throwaway (but kept) benchmark: construct an in-memory `ModelContainer` with `SchemaV1`, insert one
`StoredFocusSession` and update `StoredLiveSnapshot` in a single `ModelContext.save()`, and time it
across a representative number of iterations (e.g. 100). Record p50/p95. This is not a shipped
feature — it exists to produce one number and inform a go/no-go decision.

## Definition of Done

- [ ] `WriteLatencyBenchmarkTests.swift` runs and prints/asserts p50 and p95 commit time.
- [ ] The measured numbers are written back into [sad.md §11](../sad.md)'s top risk row, replacing
      "unproven" with the actual figures.
- [ ] **Go/no-go stated explicitly:** if p95 > 50 ms, this task's DoD is NOT met by a passing test
      alone — escalate to the Tech Lead before T5 begins; the fallback (split store) is a design
      change, not a task-level fix.
- [ ] lint + vet clean.

## Notes

Keep this test in the suite permanently (not deleted after the spike) — it becomes the regression
guard against a future SwiftData/OS change silently blowing the budget.
