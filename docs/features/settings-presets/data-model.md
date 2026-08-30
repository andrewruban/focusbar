---
status: Draft
owner: "Backend Lead"
reviewers: ["Tech Lead"]
updated_at: "2026-08-25"
feature_size: "M"
---

# Data model — settings-presets

**Stack note.** No external SQL migration tool exists in this repo — `docs/architecture-map.md`
§Migrations, `docs/adr/0003-persistence-swiftdata.md`, and `sad.md` §4 (ADR-0002/ADR-0003) fix
**SwiftData `VersionedSchema` + `SchemaMigrationPlan`** as the convention, extended here rather than
invented. Schema evolution is Swift source (`@Model` types + a `VersionedSchema` conformance +
`MigrationStage`), not `.sql` files, so this document describes `@Model` types and Swift column types,
not relational DDL. Staged migration content (below) is `.swift` + a `.down.md` note, for the same
reason `session-persistence`'s staged pair used that shape — see the audit report for the explicit
convention-adaptation note.

This is the store's **first schema change**: `SchemaV1` (session-persistence) → `SchemaV2`, adding
exactly one new entity. `StoredLiveSnapshot` and `StoredFocusSession` are unchanged; their full
definitions live in `docs/features/session-persistence/data-model.md` and are not repeated here.

## ER diagram

```mermaid
erDiagram
    StoredSettings {
        uuid id PK "fixed constant — always the same row"
        double focusSeconds "> 0, validated on read-back — AC-03/AC-04b"
        double shortBreakSeconds "> 0, validated on read-back — AC-03/AC-04b"
        double longBreakSeconds "> 0, validated on read-back — AC-03/AC-04b"
        int focusesBeforeLongBreak ">= 1, no upper bound short of a crash-safety ceiling — AC-04/AC-04b"
        bool overtimeEnabled "independent of preset — US-08"
        bool autoStartEnabled "independent of preset, not latched by the engine — US-08"
    }
```

`StoredSettings` has no relationship to `StoredLiveSnapshot` or `StoredFocusSession` — no foreign key,
no join. Nothing in this feature reads or writes more than one entity in the same operation (contrast
`session-persistence`'s `recordCompletedFocus`, which does need one atomic `save()` across two rows).

## Entities

### `StoredSettings`

| Column | Type | Constraints | Notes |
|---|---|---|---|
| `id` | `UUID` | PK, fixed constant (`SettingsStoreIdentifiers.settings`, hardcoded in `FocusData`) | Never a second value — every write is an upsert onto this one id, the same singleton-row mechanism `StoredLiveSnapshot` already uses for AC-07 there. Makes AC-12 ("one physical store, no second location") trivially true for settings too. |
| `focusSeconds` | `Double` | NOT NULL, > 0 | `AppSettings.focusDuration` converted to seconds, mirroring `StoredFocusSession`'s existing `Duration → Double` conversion (`SessionStore.asSeconds`). Fractional minutes (spec AC-03) round-trip as fractional seconds — no precision loss the picker doesn't already accept. |
| `shortBreakSeconds` | `Double` | NOT NULL, > 0 | Same conversion; `AppSettings.shortBreakDuration`. |
| `longBreakSeconds` | `Double` | NOT NULL, > 0 | Same conversion; `AppSettings.longBreakDuration`. |
| `focusesBeforeLongBreak` | `Int` | NOT NULL, >= 1 | `AppSettings.focusesBeforeLongBreak`. No upper bound short of a crash-safety ceiling (`Int`'s own range) — AC-04 blocks values below 1, naming the rule rather than clamping, and separately blocks a non-whole-number or an overflowing count with their own distinct messages (`LongBreakThresholdValidator`). |
| `overtimeEnabled` | `Bool` | NOT NULL | `AppSettings.overtimeEnabled`. Independent of preset (US-08): a preset switch never touches it. |
| `autoStartEnabled` | `Bool` | NOT NULL | `AppSettings.autoStartEnabled`. Independent of preset (US-08). The engine reads this one live rather than latching it (`public-api.md` §1.7) — that is an engine-consumption detail, not a storage one; it still commits on the same commit-on-close boundary as the other five (sad.md §6 "Auto-start toggle changes while a focus is running"). |

**Aggregate root:** root (no parent) — a single free-standing preference row.
**Access patterns:** load-by-fixed-id once at launch (sad.md §6 "Launch — restore the rhythm" flow);
upsert-by-fixed-id on commit-on-close (sad.md §6 "switch preset and close the window" /
"Editing settings" flows). Single-row reads/writes only — no range query, so no secondary index,
matching `StoredLiveSnapshot`'s existing pattern exactly.
**Constraints:** `id` is the only constraint; SwiftData's `@Attribute(.unique)` on `id`, combined with
the adapter never inserting a second row (an upsert-only API surface on `SettingsStoring`), is what
makes "exactly one row" true — no database-level singleton primitive exists to lean on instead. No
`CHECK` constraints on the four floor-only rules (`> 0` / `>= 1`): the repo's other tables don't use
`CHECK` either, and `AC-03`/`AC-04` are enforced by the settings window on input, `AC-04b` by
`SessionPersistenceCoordinator.loadSettingsAtLaunch` (via `RhythmDurationValidator`/
`LongBreakThresholdValidator`) on read-back — corrected, review round 8, R8-17: `SettingsStore`
only sanitizes a non-finite/out-of-range *seconds* value down to `.zero` before the floor check
ever runs; it does not itself enforce the floor rule, and `SettingsController` performs no
validation at all — the same input-boundary-validation convention `FocusCore` already follows.

## What is deliberately **not** a stored entity

- **Presets (Deep Work / Classic / Sprint).** Three immutable, named rhythm templates carrying four
  numbers each. They are compile-time constants (a `FocusCore`- or app-level lookup, not yet written),
  never rows — spec §8 OQ-3's default, reinforced by ADR-0003's typed-columns shape: nothing here
  stores *which* preset is active or a preset's own values, only the four numbers currently in force.
- **"Active preset" / "Custom" label.** Purely derived by comparing `StoredSettings`'s four numbers
  against the three preset constants at read time (spec §8 OQ-3, sad.md §12 glossary "Active preset" /
  "Custom") — a stored label could disagree with the numbers it's supposed to describe, so nothing is
  written for it.
- **The one-shot focus-length override (AC-08).** Applies to a single focus only and is never
  durable — it lives in the in-memory command handed to `TimerEngine.start(settings:title:)` for that
  one call, never written to `StoredSettings` or anywhere else.
- **The settings consecutive-failure counter (ADR-0002).** Kept in memory on
  `SessionPersistenceCoordinator` (`consecutiveFailures`-style field, a second counter independent of
  the session one) — not a persisted column, exactly like the existing session-write counter it
  mirrors is not one either.

## Indexes

| Index | Columns | Query it serves |
|---|---|---|
| *(none)* | — | The entity is read/written by its fixed PK only (§ Access patterns above); no sequence diagram in `sad.md` §6 shows a filtered or sorted query against `StoredSettings`. Adding one now would be the "just in case" anti-pattern this skill forbids. |

## Storage-size check (spec §6)

`StoredSettings` is a single row: `id` (16 B) + 3 × `Double` (24 B) + `Int` (8 B) + 2 × `Bool` (2 B) +
SwiftData/SQLite row overhead (≈ 50–100 B) ≈ **100–150 B**. Spec §6's ≤ 2 KB budget is scoped to
*completed sessions* (`StoredFocusSession`, unaffected by this feature); this single settings row adds
a negligible, one-time amount to the store regardless.

## Migration shape (SchemaV1 → SchemaV2)

Purely additive: one new `@Model`, zero property changes to `StoredLiveSnapshot` or
`StoredFocusSession`. The staged plan (below) therefore uses SwiftData's `.lightweight(fromVersion:
toVersion:)` stage — no custom migration closure, no data transform — which is what keeps the
upgrade-on-launch NFR (§6: ≤ 2000 ms at ≥1000 existing `StoredFocusSession` rows) trivially met: the
stage adds an empty table, it does not touch the ≥1000 existing rows at all.

**No seed / bootstrap row.** Unlike a typical first-migration seed, `SchemaV2` inserts no
`StoredSettings` row for existing installs. A launch that finds no row is read exactly like
`StoredLiveSnapshot`'s existing "no row = nothing stored yet" case (`SessionStore.loadLiveSnapshot`) —
`SettingsStore`/`SettingsController` fall back to the Deep Work preset's four numbers in memory. This is
NOT the same fallback shape AC-04b defines for a *corrupted* row (review round 3, H4/H11, amended): a
corrupted row falls back **per field** — only the invalid field(s), every other stored field and both
toggles pass through unchanged — since something WAS read, just not all of it valid. The no-row case
correctly falls back wholesale because there is nothing else to preserve. Both share the same recovery
VALUE (Deep Work's numbers) for the fields that need it, by design — no extra state to keep the two
causes apart — but only the no-row case falls back on all four at once.

## Test fixtures

Following the existing `Packages/FocusData/Tests/FocusDataTests/Support/Builders.swift` convention —
free functions, sensible defaults, per-case overrides, non-PII literals (there is no PII surface here
at all: no name/email/phone field exists on this entity).

- `makeStoredSettings(focusSeconds:shortBreakSeconds:longBreakSeconds:focusesBeforeLongBreak:overtimeEnabled:autoStartEnabled:)` —
  a `StoredSettings` row; defaults to the Deep Work preset's numbers (the spec's stated default rhythm)
  so most tests need no overrides.
- `makeCorruptStoredSettings(...)` — a `StoredSettings` row with one field deliberately out of range
  (e.g. `focusSeconds: -1` or `focusesBeforeLongBreak: 0`), exercising AC-04b without hand-crafting a
  torn file — mirrors `makeCorruptSnapshotData()`'s role in the `session-persistence` fixtures.
- Reuses the existing `makeTestStoreContainer()` / `makeStoreContainer(at:)` factories
  (`Packages/FocusData/Tests/FocusDataTests/Support/Builders.swift`) — `StoredSettings` is one more
  model in the same `ModelContainer`, not a second store; no new factory is needed for the container
  itself.

No real-looking PII: every field is a numeric rhythm value or a boolean; there is no free-text or
identity-shaped column on this entity to guard.
