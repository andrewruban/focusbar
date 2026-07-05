# Persistence (SwiftData) Changes — 2026-07

> Milestone: v0.0.1 — "Timer Core & Project Foundation"

## Summary

**No persistence code shipped this month — by design.** The `timer-core` engine is deliberately **pure and in-memory**: it holds transient session state and *emits* a serializable `Snapshot` + `FocusSession` records, but it writes nothing to disk. Storing and reloading those values is a separate feature (**Month 2 — persistence & restore**).

This separation is a deliberate architectural decision (ADR-0001 / spec §3): keeping the trust-critical reconciliation logic free of I/O is what makes it a pure, exhaustively testable function.

## New models / fields

None in a datastore. The engine did, however, define the **value types** a future SwiftData layer will store:

- `Snapshot` — the live-session restore value (embeds latched settings, `capturedAt`, `title`, cycle).
- `FocusSession` — the completed-focus record (`planned / actual / overtime`, `title`).

These are `Codable`, so the Month-2 store serializes them directly.

## Migrations (up / down)

None. `docs/features/timer-core/data-model.md` is explicitly a **value-type model with no datastore and no migrations** this month. The migration *convention* is fixed for later: SwiftData `VersionedSchema` + `SchemaMigrationPlan`, initial `SchemaV1` (architecture-map §Migrations, ADR-0003).

## Indexes / seed data / relationships

None — no datastore yet.

## ERD

N/A this month (no tables). The value-type relationships (`Snapshot` embeds `LatchedSettings` + `Cycle`) are documented in `contracts/public-api.md` §1.

## Rollback plan

N/A — nothing persisted, nothing to roll back. The engine's own defensive story (reset-to-idle on a corrupt snapshot, AC-14) is the analogue and is fully tested.

## Impact on existing data

None — there is no existing data. The first schema arrives in Month 2.
