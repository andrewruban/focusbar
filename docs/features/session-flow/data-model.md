---
status: Draft
owner: "Andrii R"
reviewers: []
updated_at: "2026-09-17"
feature_size: "M"
---

# Data model — session-flow

**Stack note:** this repo has no SQL migration tool — persistence is SwiftData
`VersionedSchema` + `SchemaMigrationPlan` (`docs/architecture-map.md` §Migrations; corroborated
directly against `Packages/FocusData/Sources/FocusData/Schema/SchemaV1.swift` /
`SchemaV2.swift`). Every convention below is **detected from those two files and followed**, not
imposed: UUID PKs, no audit columns, no `CHECK` constraints, validation at the app/domain boundary,
one `.lightweight` migration stage per version bump. The three tables below are the sole content
of `SchemaV3` — sad.md §2's hard constraint (verified against the real aliasing hazard in
`SchemaV1`/`SchemaV2`) forbids touching `StoredSettings`, `StoredFocusSession`, or
`StoredLiveSnapshot` in any way.

## ER diagram

```mermaid
erDiagram
    StoredFocusSession ||--o| StoredSessionNote : "may have"
    StoredSessionNote {
        uuid id PK
        string noteText
    }
    StoredRecentTask {
        uuid id PK
        string name
        date lastUsedAt
    }
    StoredNotificationSoundPreference {
        uuid id PK
        bool soundMuted
    }
```

`StoredFocusSession` is shown only for the conceptual 1:1 relationship — it is an **existing,
untouched** entity (no FK column, no `@Relationship` macro; `StoredSessionNote.id` simply equals
the matching session's `id`, the same "shared identity, no formal relationship" pattern every
existing table in this schema already uses). `StoredRecentTask` and
`StoredNotificationSoundPreference` are fully independent of any session.

## Entities

### `StoredSessionNote`

| Column | Type | Constraints | Notes |
|---|---|---|---|
| `id` | UUID | `@Attribute(.unique)`, PK | Equals the `FocusSession.id` this note belongs to — not app-generated independently |
| `noteText` | String? | none | ≤200 chars, enforced at the UI input boundary (spec AC-12), never at this layer, matching `StoredFocusSession.title`'s existing convention |

**Aggregate root:** itself.
**Access patterns:** "does session `X` have a resolved note?" → existence check by `id` (the PK
lookup SwiftData already indexes; AC-13's spec 12 (US-05): "find the oldest unnoted focus" (Flow G)
→ a set-difference between `StoredFocusSession` ids and `StoredSessionNote` ids, ordered by
`StoredFocusSession.completedAt` — no index beyond each table's own PK is needed at this row count.
**Constraints:** none beyond the unique PK — no `CHECK`, no audit columns, matching the repo.
**Domain invariant carried here (not a DB constraint):** the row's mere *existence* means "resolved"
(noted or explicitly skipped) — `noteText == nil` with a row present means "skipped"; no row at all
means "not yet asked." This is an app-layer distinction (sad.md §4 ADR-0002), not something SwiftData
enforces.

### `StoredRecentTask`

| Column | Type | Constraints | Notes |
|---|---|---|---|
| `id` | UUID | `@Attribute(.unique)`, PK | App-generated per entry, unlike `StoredSessionNote`'s borrowed id |
| `name` | String | none | ≤200 chars (spec AC-04), case-insensitively deduped at the app boundary before any write |
| `lastUsedAt` | Date | none | Drives most-recent-first ordering (spec AC-03) and least-recently-used eviction past 20 entries (AC-04) |

**Aggregate root:** itself — fully independent of `StoredFocusSession`.
**Access patterns:** "offer up to 5 prefix matches, most-recent-first" (Flow E) → read all ≤20 rows,
filter + sort in the app layer (see Indexes below for why no DB index is added); "evict
least-recently-used past 20" → same full read, no separate query.
**Constraints:** none beyond the unique PK.

### `StoredNotificationSoundPreference`

| Column | Type | Constraints | Notes |
|---|---|---|---|
| `id` | UUID | `@Attribute(.unique)`, PK | Fixed singleton constant (`SessionEnrichmentStoreIdentifiers.notificationSoundPreference`), mirroring `SettingsStoreIdentifiers.settings`'s pattern — never a second row |
| `soundMuted` | Bool | none | Default `false` (sound on) — spec AC-11 |

**Aggregate root:** itself.
**Access patterns:** read/write by the one fixed id — identical shape to `StoredSettings`.
**Constraints:** none beyond the unique PK.

## Indexes

No additional index beyond each table's own unique-PK index (which SwiftData creates automatically)
is justified:

| Table | Row count ceiling | Why no extra index |
|---|---|---|
| `StoredSessionNote` | One row per ever-completed focus | Every access is a PK (`id`) lookup — already indexed |
| `StoredRecentTask` | ≤20 rows, by design (spec AC-04) | A full scan of ≤20 rows is faster than the overhead of maintaining an index would justify — matches the sad.md §10 QG-3 ≤50ms budget with large margin (measured precedent: `SettingsStore`/`SessionStore` p95 ≤1.3ms on comparably small tables) |
| `StoredNotificationSoundPreference` | Exactly 1 row | PK lookup only |

This is a deliberate "no just-in-case index" call, not an oversight — adding one would cost writes
for zero read benefit at this data volume.

## Test fixtures

Following the existing `Packages/FocusData/Tests/FocusDataTests/Support/Builders.swift` convention
(builder functions, not raw fixture files):

- `makeStoredSessionNote(id:noteText:)` — defaults `noteText` to `nil` (the "skipped" shape); a
  distinct `makeCorruptStoredSessionNote(...)` is **not needed** — there is no invalid state to
  simulate (an optional `String?` has no corrupt encoding to defend against, unlike
  `StoredSettings`'s numeric floor violations).
- `makeStoredRecentTask(id:name:lastUsedAt:)` — builds one history entry; a test helper
  `makeStoredRecentTaskHistory(count:)` builds a full 20-entry set with descending `lastUsedAt` for
  eviction tests.
- `makeStoredNotificationSoundPreference(soundMuted:)` — defaults `soundMuted` to `false`.

No PII risk: every fixture name is a literal test string (`"Review PR #482"`-style), never a
real-looking personal name or email.
