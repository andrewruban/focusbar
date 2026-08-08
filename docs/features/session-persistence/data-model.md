---
status: Draft
owner: "Backend Lead"
reviewers: ["Tech Lead"]
updated_at: "2026-08-05"
feature_size: "M"
---

# Data model — session-persistence

**Stack note.** The repo has no external SQL migration tool — `docs/adr/0003-persistence-swiftdata.md`
and `sad.md` §8 fix **SwiftData `VersionedSchema` + `SchemaMigrationPlan`** as the convention. There is
no live `migrations/` tree; schema evolution is Swift source (`@Model` types + a `VersionedSchema`
conformance), not `.sql` files. This document therefore describes `@Model` types and Swift column
types, not a relational DDL vocabulary — the template's SQL-style columns are translated to their
SwiftData equivalents throughout. Staged migration content (below) is `.swift`, not `.sql`, for the
same reason; see the audit report for the explicit convention-adaptation note this skill's protocol
requires when it deviates from a literal `.up.sql`/`.down.sql` pair.

This is `SchemaV1` — the feature's first and only schema version; there is nothing to migrate *from*.

## ER diagram

```mermaid
erDiagram
    StoredLiveSnapshot {
        uuid id PK "fixed constant — always the same row"
        int schemaVersion "engine validity-gate field, AC-05"
        blob snapshotData "JSON-encoded Snapshot (Codable, round-trip tested)"
        bool restoreBannerPending "AC-01"
        bool unrestorableStatePending "AC-05"
        bool damagedHistoryPending "AC-05b"
        bool writeFailurePending "AC-10"
    }
    StoredFocusSession {
        uuid id PK "== FocusSession.id, engine-minted"
        double plannedSeconds "Duration, seconds"
        double actualSeconds "Duration, seconds"
        double overtimeSeconds "Duration, seconds"
        string title "nullable, <= 200 chars, never truncated"
        timestamp completedAt "app-stamped at write time — NOT in the frozen domain type"
    }
```

`StoredLiveSnapshot` and `StoredFocusSession` are **not related by a foreign key**. ADR-0002's
guarantee is transactional, not relational: a completed focus's row and the snapshot row's advance
commit in the same `ModelContext.save()`, but nothing points from one to the other — the "exactly
once" invariant lives in the atomicity of the write, not in a join.

## Entities

### `StoredLiveSnapshot`

| Column | Type | Constraints | Notes |
|---|---|---|---|
| `id` | `UUID` | PK, fixed constant (`SessionStoreIdentifiers.liveSnapshot`, hardcoded in `FocusData`) | Never a second value — every write is an upsert onto this one id, which is the mechanism behind AC-07's "at most one live snapshot is ever retained." |
| `schemaVersion` | `Int` | NOT NULL | Mirrors `Snapshot.schemaVersion`; kept as a real column (not buried in the blob) so a version mismatch can be detected without decoding the payload. |
| `snapshotData` | `Data` | NOT NULL | The whole `Snapshot` struct, JSON-encoded (`JSONEncoder`/`JSONDecoder`, matching the existing round-trip test in `Packages/FocusCore/Tests/FocusCoreTests/Model/SnapshotTests.swift`). Decode failure **is** the AC-05 corruption signal — no separate validity check needed. |
| `restoreBannerPending` | `Bool` | NOT NULL, default `false` | AC-01 — set `true` in the same write as a successful launch restore. |
| `unrestorableStatePending` | `Bool` | NOT NULL, default `false` | AC-05 — set `true` when `snapshotData` fails to decode or fails the engine's validity gate. |
| `damagedHistoryPending` | `Bool` | NOT NULL, default `false` | AC-05b — set `true` when a `StoredFocusSession` row fails to decode during the launch history scan. |
| `writeFailurePending` | `Bool` | NOT NULL, default `false` | AC-10 — set `true` after 2 consecutive failed writes on **any** path (transition, restore, wake, exit). |

**Aggregate root:** root (no parent).
**Access patterns:** load-by-fixed-id on every restore/wake (flows 1, 3); upsert-by-fixed-id on every
transition, cancellation, and notice state change (flows 1–6). Single-row reads/writes only — no
range query, so no secondary index.
**Constraints:** `id` is the only constraint; SwiftData's `@Attribute(.unique)` on `id` combined with
the store adapter **never inserting a second row** (an upsert-only API surface on `SessionStoring`) is
what makes "exactly one row" true — not a database-level singleton constraint, which SwiftData has no
native way to express.

### `StoredFocusSession`

| Column | Type | Constraints | Notes |
|---|---|---|---|
| `id` | `UUID` | PK, engine-minted (never re-minted or re-mapped by the app, §8) | Matches `FocusSession.id` verbatim — the identity that makes an insert idempotent if the same record is ever offered twice (defense in depth; ADR-0002 already prevents the offer from happening twice). |
| `plannedSeconds` | `Double` | NOT NULL, ≥ 0 | `Duration.planned` converted via `.timeInterval` at write time; converted back via `.seconds(_:)` at read time. |
| `actualSeconds` | `Double` | NOT NULL, ≥ 0 | Same conversion. |
| `overtimeSeconds` | `Double` | NOT NULL, ≥ 0, default `0` | Same conversion; `0` when overtime is disabled. |
| `title` | `String?` | nullable, ≤ 200 characters (spec §6) | Stored and rendered as opaque plain text — never interpreted (spec §6.1). The 200-char cap is enforced at input (the picker); this column has no DB-level length constraint because the repo's other tables don't use `CHECK` — the input guard is the sole enforcement point, matching existing convention. |
| `completedAt` | `Date` | NOT NULL | **App-added, not part of the frozen `FocusSession`.** Stamped by `SessionPersistenceCoordinator` at write time (the moment the record is offered to the store), not derived from any engine field — the engine emits no completion timestamp. Unused by any acceptance criterion this month; exists so Month 5's Today view needs no migration. |

**Aggregate root:** root (no parent) — append-only history, one row per completed focus.
**Access patterns:** insert-only this month (flow 2's transition write, flow 1/3's reconcile-emitted
record). A full-table read happens once, at launch, to check for decode failures (flow 5) — at the
volumes this feature ships at (§7: single Engineer, ~6–12/day) a table scan is adequate; a
`completedAt` **index** is deliberately **not** added yet, because there is no query that filters or
sorts by it this month (the anti-pattern this skill forbids is exactly indexing "just in case" —
Month 5 adds the index when it adds the query).
**Constraints:** `id` PK/unique. No FK (no parent entity). No `CHECK` constraints, matching the
repo's existing convention (`Packages/FocusCore` validates at the command boundary, not in storage).

## Indexes

| Index | Columns | Query it serves |
|---|---|---|
| *(none)* | — | Both entities are read by fixed PK or full-table scan at this feature's volumes (§7 NFR); no sequence diagram shows a filtered or sorted query this month. Adding one now would be the "just in case" anti-pattern this skill forbids. |

## Storage-size check (spec §6)

`StoredFocusSession` at a 200-character UTF-8 title: `id` (16 B) + 3 × `Double` (24 B) + `title`
(≤ 800 B worst-case UTF-8) + `completedAt` (8 B) + SwiftData/SQLite row overhead (≈ 50–100 B) ≈
**900 B–1 KB**, comfortably inside the spec's ≤ 2 KB budget. `StoredLiveSnapshot` is a single row —
its size is irrelevant to the per-record budget, which spec §6 scopes to *completed sessions*.

## Test fixtures

Following the existing `Packages/FocusCore/Tests/FocusCoreTests/Support/Builders.swift` convention —
free functions, sensible defaults, per-case overrides, non-PII literals. These live in
`Packages/FocusData/Tests/FocusDataTests/Support/Builders.swift`, alongside the store's own tests.

- `makeSnapshot(schemaVersion:state:capturedAt:title:)` — a domain `Snapshot`; defaults to an idle state at the fixed clock `Date(timeIntervalSince1970: 1_700_000_000)` (deterministic) with the standard 1500/300/900/4 latched settings. Tests hand this to `SessionStore`, which does the domain → row encoding; there is no builder for `StoredLiveSnapshot` itself.
- `makeFocusSession(id:planned:actual:overtime:title:)` — a domain `FocusSession`; defaults to a 25-minute (1500 s) completed focus, `title: "deep-work block"` (matches the engine-test fixture literal — non-PII). Same rule: the `StoredFocusSession` row is produced by the store, not by a fixture.
- `makeCorruptSnapshotData()` — a `Data` value that is valid bytes but fails `JSONDecoder` — exercises AC-05 without needing to hand-craft a torn file.
- Two `ModelContainer` factories, both routed through one private `makeContainer`: `makeTestStoreContainer()` (in-memory) is the default and is what every `SessionStoreTests` case uses; `makeStoreContainer(at:)` opens a **real on-disk** container and is used deliberately where in-memory would measure the wrong thing — storage growth and write latency (`StorageBudgetTests`). These two are not the *only* construction path: `ScaffoldSmokeTests` and `WriteLatencyBenchmarkTests` construct `ModelContainer` inline, bypassing both factories and the defence-in-depth lock in `makeContainer` (review round 21, F175). There is no rule against on-disk containers in package tests, and no rule that they get deleted afterward: `StorageBudgetTests` deliberately leaves its temp directory behind, because SwiftData keeps writing through a background queue after the last `await` returns, so tearing the store file out from under a still-live `ModelContainer` is its own hazard — `NSTemporaryDirectory()` reclaims the ~1 MB anyway (review round 20, F169).

No real-looking PII: all titles are the literal `"deep-work block"` or `nil`; no email/name/phone anywhere in a fixture.
