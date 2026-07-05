# Data-model audit — timer-core — 2026-07-05

## Outcome: value-type model, no migrations (user-confirmed)

`timer-core` is a no-persistence `library-sdk` headless engine (spec §3 — "writes nothing to disk
or a datastore"; §1¶4 — "transient state in memory only"). The standard `data-model` output
(relational tables + staged `.up.sql`/`.down.sql`) **does not apply** — there is no database. The
user chose **Option A**: document the engine's in-memory Swift **value types** as the data model,
with **no migrations**.

- **Written:** `docs/features/timer-core/data-model.md` — `erDiagram` + entity tables for
  `FocusSession`, `Snapshot`, `LatchedSettings`, `Cycle`, `AppSettings`, with fields / types /
  runtime invariants.
- **Migrations staged:** **none.** No `docs/features/timer-core/migrations/` tree, no SQL. Nothing
  written to the live `migrations/` tree either.

## Promote-time hint

N/A — there is nothing to promote. The persistence stack is **SwiftData `VersionedSchema`**
(architecture-map §Migrations — "no external migration tool"), and the store + schema are owned by
the **separate future session-persistence feature**, which maps `Snapshot` + `FocusSession` to
`SchemaV1`. `Snapshot.schemaVersion` starts at **1**.

## Self-checks (stack-agnostic, adapted for no-DB)

1. **Naming matches the repo's convention** — ✓ Swift value-type naming; `FocusSession.id` is `UUID`
   (architecture-map §Conventions).
2. **Down reversibility** — N/A (no migrations to reverse).
3. **FK indexes** — N/A (no datastore; the "embeds" relationships are value composition, not
   foreign-key references — no ids held between types).
4. **Convention adherence** — ✓ follows the repo: `FocusCore` owns domain value types + ports
   (`Snapshot` owned by the engine per ADR-0004), persistence is a separate "dumb storage" module.
   **Flagged deviation:** produced a value-type model instead of SQL migrations — deliberate,
   user-confirmed, because the feature has no datastore.

## Drift detection

N/A — greenfield repo, no domain-layer source exists yet (the scaffold is not materialized). Nothing
to diff a struct against. Re-run drift once `implement` has produced the `FocusCore` types.

## `<!-- TBD -->` items

None. All field shapes + invariants are pinned from spec §5 ACs (AC-07/09/14/17/19) and the SAD ADRs.

## Next stage

`api timer-core` — the `library-sdk` public-API contract (`contracts/public-api.md`): the command
signatures + these value types are the contract.
