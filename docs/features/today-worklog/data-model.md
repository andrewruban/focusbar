---
status: Draft
owner: "Andrii R"
reviewers: []
updated_at: "2026-12-17"
feature_size: "M"
---

# Data model — today-worklog

**Stack note:** this repo has no SQL migration tool. Persistence is SwiftData `VersionedSchema` +
`SchemaMigrationPlan`, and the conventions below are detected from
`Packages/FocusData/Sources/FocusData/Schema/SchemaV1.swift`, `SchemaV2.swift` and `SchemaV3.swift`
and followed: UUID primary keys, no audit columns, no `CHECK` constraints, validation at the app
boundary, shared identity instead of `@Relationship`, one `.lightweight` migration stage per version.

This feature is a reader. It adds **one** new model — the overtime-as-focus preference
(`adr/0004`) — and changes no existing model. Everything the Today view shows is read from two
models that already exist.

## ER diagram

```mermaid
erDiagram
    StoredFocusSession ||--o| StoredSessionNote : "may have"
    StoredFocusSession {
        uuid id PK
        double plannedSeconds
        double actualSeconds
        double overtimeSeconds
        string title
        date completedAt
    }
    StoredSessionNote {
        uuid id PK
        string noteText
    }
    StoredWorklogPreference {
        uuid id PK
        bool overtimeCountsAsFocus
    }
```

`StoredFocusSession` and `StoredSessionNote` are **existing and untouched** — shown because the day
read uses them. The line between them is conceptual: there is no foreign-key column and no
`@Relationship`; a note's `id` equals its session's `id`. `StoredWorklogPreference` is new and
stands alone.

## Entities

### `StoredWorklogPreference` — new, `SchemaV4`

| Column | Type | Constraints | Notes |
|---|---|---|---|
| `id` | UUID | `@Attribute(.unique)`, PK | Fixed singleton constant `WorklogStoreIdentifiers.worklogPreference` (…0004), after the three fixed ids already in use (…0001 live snapshot, …0002 settings, …0003 sound preference). Never a second row |
| `overtimeCountsAsFocus` | Bool | none | Model default `true`. A **missing row also reads as `true`** — an install that never saved the setting counts overtime as focus time (spec AC-14) |

**Aggregate root:** itself.
**Access patterns:** read and upsert by the one fixed id — the shape `StoredSettings` and
`StoredNotificationSoundPreference` already have (sad.md §6, "The Engineer changes the
overtime-as-focus setting").
**Constraints:** none beyond the unique PK. A `Bool` has no invalid stored value, so there is no
corrupt-on-read case to design for.
**Why its own model:** `adr/0004` — not a column on `StoredNotificationSoundPreference` (a worklog
preference filed under a sound row) and not `UserDefaults` (a second home for settings that the
coordinator's failure accounting cannot see).

### `StoredFocusSession` — existing, read only, unchanged

| Column | Type | Used by this feature as |
|---|---|---|
| `id` | UUID | The session's identity, and the key its note is looked up by |
| `plannedSeconds` | Double | Pomodoro test: `actual ≥ planned`, on exact values |
| `actualSeconds` | Double | Focus portion and overtime of the line |
| `overtimeSeconds` | Double | The line's overtime, and the overtime total |
| `title` | String? | Focus intent; blank-only reads as absent (spec AC-07) |
| `completedAt` | Date | **Recording time** — day attribution, the time shown on the line, and the sort key |

`completedAt` is stamped at write time by `SessionStore.recordCompletedFocus`. It was added in
`SchemaV1` for this feature ("exists so Month 5's Today view needs no migration to add it later"),
which is why no column is added now. A row that fails `asDomainRecord()`'s duration checks is left
out of the day's entries and counted as damaged; its `completedAt` is still readable, so a damaged
row is attributed to its own day and does not raise the incomplete statement on another day
(spec AC-13, `adr/0001`).

### `StoredSessionNote` — existing, read only, unchanged

| Column | Type | Used by this feature as |
|---|---|---|
| `id` | UUID | Equals the session's `id` |
| `noteText` | String? | The post-session note; a row with `nil` text ("skipped") and no row at all both show no note |

## Access patterns

| # | Query | Source flow (sad.md §6) | Served by |
|---|---|---|---|
| Q1 | Sessions with `completedAt` in the half-open window `[start of day, start of next day)`, oldest first | every showing of Today, every store-revision change while Today shows, the day boundary, before every copy | a filtered, sorted fetch on `StoredFocusSession` — no index (see below) |
| Q2 | Notes whose `id` is among the ids returned by Q1 | same | the unique-`id` index SwiftData already keeps |
| Q3 | The one `StoredWorklogPreference` row by its fixed id | before every aggregation, and the settings window | the unique-`id` index |
| W1 | Upsert of the one `StoredWorklogPreference` row | changing the setting | the unique-`id` index |

## Indexes

No index is added. This closes the open question in spec §8 and sad.md §11 ("does the day fetch
need an index on the recording time?") — **resolved 2026-12-17: no index**, for two independent
reasons.

1. **It is not needed.** Q1 followed by Q2 was measured on an on-disk store built through the
   production migration plan, holding 1 500 sessions of which 50 fall in the queried day, half of
   them with a note — the fixture spec §6 names. 100 iterations, each on a fresh `ModelContext` so
   no row cache helps, reading every field the worklog uses:

   | | Measured | Budget (spec §6, Today view ready) |
   |---|---|---|
   | p50 | 0.71 ms | — |
   | p95 | 0.98 ms | ≤ 100 ms |
   | slowest (the first, cold) | 1.35 ms | — |

   Apple M4 Pro, macOS 27.2.1, debug build. This is the fetch alone — not the whole "Today view
   ready" row, which also includes aggregation and rendering and is measured in `implement` by the
   test sad.md §10 names. The fetch uses about one hundredth of that budget.
2. **It could not be declared anyway.** SwiftData's `#Index` macro is available from macOS 15; this
   app's minimum is macOS 14.0 (checked in the SDK's `SwiftData.swiftinterface`: `@available(macOS
   15, …) macro Index`). Declaring one would mean raising the deployment target.

The measurement was a throwaway test and is not in the tree. `implement` adds the permanent budget
test beside `StorageBudgetTests`.

| Table | Rows | Why no extra index |
|---|---|---|
| `StoredFocusSession` | grows by one per completed focus; 1 500 ≈ several months of use | Q1 measured at 0.98 ms p95 against a 100 ms budget |
| `StoredSessionNote` | at most one per session | every access is by unique `id` |
| `StoredWorklogPreference` | exactly 1 | unique-`id` lookup only |

## Migration

One stage, staged in `migrations/01_add_worklogpreference.up.swift`:
`.lightweight(fromVersion: SchemaV3.self, toVersion: SchemaV4.self)`. It is purely additive — one
new model, no change to any existing one — the same shape as the two stages already shipped.
`SchemaV4.models` is `SchemaV3.models` plus `StoredWorklogPreference`. Rollback is documented, not
scripted (`migrations/01_add_worklogpreference.down.md`): SwiftData has no reverse stage.

## Test fixtures

Builder functions in `Packages/FocusData/Tests/FocusDataTests/Support/Builders.swift`, as the repo
already does — nothing in `migrations/`:

- `makeStoredWorklogPreference(overtimeCountsAsFocus:)` — defaults to `true`.
- `makeStoredFocusSession(id:planned:actual:overtime:title:completedAt:)` — one stored session at a
  chosen recording time; the day-attribution tests place rows either side of a window edge.
- `makeWorklogDayStore(at:total:today:dayStart:)` — an on-disk store with `total` sessions of which
  `today` fall in the day starting at `dayStart`, every second one with a note; the fixture of the
  measurement above and of the permanent budget test.
- The existing `makeTestStoreContainer()` and `makeStoreContainer(at:)` move from `SchemaV3` to
  `SchemaV4`.

No PII: titles and notes are literal test strings.
