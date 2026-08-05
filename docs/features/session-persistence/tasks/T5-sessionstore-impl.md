---
id: T5
title: "SessionStore: SwiftData implementation of SessionStoring"
layer: "infra"
deps: ["T2", "T3", "T4"]
acs: ["AC-05", "AC-05b", "AC-06", "AC-06b", "AC-07"]
files_hint: ["Packages/FocusData/Sources/FocusData/SessionStore.swift", "Packages/FocusData/Sources/FocusData/StoreContainer.swift", "Packages/FocusData/Tests/FocusDataTests/SessionStoreTests.swift"]
owner: "Tech Lead"
estimate: "L"
status: "todo"
---

# T5 — SessionStore: SwiftData implementation of SessionStoring

## Why

Derives from [ADR-0002](../adr/0002-hold-the-live-snapshot-and-the-history-in-one-transactional-store.md)
(one transaction for record + snapshot), [ADR-0003](../adr/0003-put-the-swiftdata-adapter-in-a-new-focusdata-package.md)
(lives in `FocusData`), and [data-model.md](../data-model.md) (exact field mapping). This is where
the feature's core trust guarantee — exactly-once, no ghosts — is actually implemented, so it carries
the heaviest test bar in the epic.

## What

`SessionStore.swift` — a `SessionStoring` conformance that:

- Owns its own `ModelContext`, runs off the main actor (per T3's measured budget).
- Upserts `StoredLiveSnapshot` at the fixed `SessionStoreIdentifiers.liveSnapshot` id — never inserts
  a second row.
- The combined append-record-and-advance-snapshot operation is a single `ModelContext.save()`.
- Decoding `snapshotData` on load: a `JSONDecoder` failure (or an engine validity-gate failure) is
  reported as "unrestorable," never a crash.
- The history-scan query (for AC-05b) decodes each row independently — one bad row is skipped and
  reported, the rest still count.

`StoreContainer.swift` — `ModelContainer` construction wired to `SchemaV1` /
`SessionSchemaMigrationPlan` (from T2), plus a factory for an **in-memory** container the test suite
uses (never the real on-disk one in a test run).

## Definition of Done

- [ ] Unit test: writing the live snapshot twice in a row still leaves exactly one
      `StoredLiveSnapshot` row (AC-07).
- [ ] Unit test: the combined append+advance call is atomic — a mid-write failure (injected) leaves
      neither the record nor the snapshot advance applied, never one without the other (AC-06, AC-06b).
- [ ] Unit test: an undecodable `snapshotData` blob is reported as unrestorable, not thrown as an
      unhandled error (AC-05).
- [ ] Unit test: a history query with one undecodable row among several returns the readable ones and
      flags the damage — the readable rows are unaffected (AC-05b).
- [ ] All tests run against the in-memory `ModelContainer` from `StoreContainer.swift` — no test
      writes to a real on-disk file.
- [ ] lint + vet clean.

## Notes

Do not proceed past this task's write-path implementation if T3 flagged a budget miss — see T3's
go/no-go note. This task and T6 (coordinator's transition-write path) can be built in parallel against
the T4 protocol; T7 is where they're integrated together.
