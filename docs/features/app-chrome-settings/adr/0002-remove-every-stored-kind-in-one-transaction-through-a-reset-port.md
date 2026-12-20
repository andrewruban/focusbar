---
status: Accepted
owner: "Andrii R"
reviewers: []
updated_at: "2026-12-19"
feature_size: "M"
ticket: "app-chrome-settings"
---

# 0002 — Remove every stored kind in one transaction through a LocalDataResetting port that only the coordinator calls

- **Status:** Accepted
- **Date:** 2026-12-19
- **Deciders:** the SAD's author, under the owner's standing instruction of 2026-12-17 to take the
  recommended option. Not individually reviewed by the owner (Andrii R).

## Context

A reset must remove every stored record (spec AC-09) or none (AC-13). The store is one
`ModelContainer` shared by four actor adapters, each of which owns a slice of the seven kinds in
`SchemaV4.models` and opens a fresh `ModelContext` per call. No adapter can delete another's kinds,
and four deletes through four adapters are four transactions. The confirmation also needs the
counts of sessions, notes and recent task names (AC-09).

## Decision drivers

- Spec AC-13 and §6 "Reset atomicity": 0 records removed when the removal fails partway.
- Spec §6 "Reset completeness": 0 records of any stored kind afterwards, checked against every kind
  of the current schema, "so a kind added later fails it until reset covers it".
- Spec §6 "Reset duration": ≤ 2 s p95 on 10 000 sessions, 10 000 notes and 500 recent task names.
- `CLAUDE.md`: only the coordinator touches the store.

## Considered options

1. **A new `LocalDataResetting` port in `FocusData`** — `localDataCounts()` and
   `removeAllLocalData()` — implemented by a new `LocalDataStore` actor over the same container. It
   deletes each model type listed by the current schema's `models` in one `ModelContext` and saves
   once.
2. **One delete method added to each of the four existing ports**, called in sequence by the
   coordinator.
3. **Delete the store's files and build a new container**, swapping it into every adapter.

## Decision outcome

**Chosen:** Option 1. It is the only option where the store itself is all-or-nothing: option 2 is
four transactions, so a failure after the first leaves a partial reset; option 3 has to replace the
container under four live actors and the coordinator mid-launch, and a failure between deleting and
re-creating leaves no store at all. Listing kinds from the schema's own `models` makes the
completeness row structural rather than a list someone must remember to extend.

## Consequences

**Positive**
- One save: SQLite commits all deletions or none.
- A kind added in a later schema stage is removed without touching this code, and the completeness
  test (which enumerates the same list) proves it.

**Negative**
- A fifth adapter over the shared container. It is the first that writes to kinds another adapter
  owns; its doc says so, and only the coordinator holds it.
- Deleted rows leave freed pages in the database file until SQLite reuses them; spec §3 excludes
  secure erasure.

**Neutral**
- The deletions must be staged in the one context and written only by its single save. Whether
  the platform's per-type batch delete is staged or writes at once is not assumed: the on-disk
  atomicity test (SAD §10) decides it, and if it writes at once the adapter fetches and deletes the
  rows of each kind in the context instead. The speed on 20 000 rows is measured by the §6
  benchmark either way.
- *Outcome (T1, 2026-12-19):* the atomicity test decided it — with the per-type batch delete, a
  removal whose save never ran had already emptied every kind on disk, so the batch delete writes
  at once on this platform. `LocalDataStore` fetches and deletes per row and saves once; the §6
  benchmark measured p95 615 ms on a developer machine (the CI runner's figure closes the row).

## Links

- Spec: [[../spec.md]] AC-09, AC-13; §6 Reset completeness, Reset atomicity, Reset duration
- SAD: [[../sad.md]] §4 (choice 2), §5
- Related ADR: [[0003-reset-in-a-fixed-order-behind-a-session-start-latch]]
