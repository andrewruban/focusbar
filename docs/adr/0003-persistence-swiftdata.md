# ADR 0003 — Persistence: SwiftData with VersionedSchema migrations

- **Status:** Accepted
- **Date:** 2026-07-03
- **Deciders:** FocusBar author (via `survey`)

## Context

FocusBar is local-first with no account and no network (N4). It stores a growing history of
`FocusSession` records plus a single `AppSettings`. Reliability is a launch gate: never lose a session,
atomic writes, correct restore across relaunch/sleep/wake (N1, R5). The spec (§8) names **SwiftData**,
with SQLite as a fallback "only if SwiftData proves limiting."

## Decision

Use **SwiftData** as the persistence layer:

- `@Model` types live in `Packages/FocusData`; all access is behind the `SessionStoring` /
  `SettingsStoring` ports so the core stays storage-agnostic ("DB as dumb storage").
- Schema evolution uses SwiftData **`VersionedSchema` + `SchemaMigrationPlan`**. The initial schema is
  `SchemaV1`; each future model change adds a `SchemaVN` and a migration stage. This is the migration
  convention `data-model` follows (there is no external migration tool).
- IDs are `UUID` (`FocusSession.id`).

**Fallback:** if SwiftData blocks a hard requirement (e.g. the live-timer-state restore proves
unreliable), drop to a direct SQLite store behind the same ports — the port boundary makes this swap
local to `FocusData`.

## Consequences

- (+) Minimal boilerplate, native, integrates with Observation; on-device by default (privacy).
- (+) The port boundary keeps the fallback cheap and the core untouched.
- (−) SwiftData is comparatively young; migration/edge behavior needs test coverage. The port + fallback
  is the hedge.
