---
status: Accepted
owner: "Andrii R"
reviewers: []
updated_at: "2026-08-23"
feature_size: "M"
ticket: "settings-presets"
---

# 0003 — Typed columns for stored settings

- **Status:** Accepted
- **Date:** 2026-08-16
- **Deciders:** Andrii R (during the `design` Socratic walk)

## Context

`SchemaV2` needs a new `@Model` to hold the six rhythm-settings fields durably. The existing schema
already has two different precedents for how a `@Model` can shape its data, and this is the store's
first-ever schema change (spec §1 Traceability), so the shape chosen here sets the pattern for whatever
follows it.

## Decision drivers

- Spec AC-04b: a corrupted stored value must fall back to Deep Work's numbers with a notice — easiest
  to detect and act on per-field.
- The six values are simple scalars (four numeric durations/threshold, two booleans), not a nested
  enum-based value.
- Migration simplicity: `SchemaV1` → `SchemaV2` is the first real migration this store has ever run;
  the simpler the added shape, the less that can go wrong in `SessionSchemaMigrationPlan.stages`.

## Considered options

1. **Typed columns** (mirrors `StoredFocusSession`) — a new `StoredSettings` `@Model` with one column
   per field: `focusSeconds`, `shortBreakSeconds`, `longBreakSeconds` (each a `Double`, seconds —
   corrected from an earlier draft naming these `*Minutes`; `data-model.md`'s "why seconds, not
   minutes" rationale, written after this decision, is what the shipped shape actually follows —
   review round 5, NEW-5), `focusesBeforeLongBreak`, `overtimeEnabled`, `autoStartEnabled`.
2. **A single JSON blob** (mirrors `StoredLiveSnapshot`) — one `settingsData: Data` column holding a
   JSON-encoded `AppSettings`-shaped value.

## Decision outcome

**Chosen:** Option 1 — typed columns. `StoredLiveSnapshot`'s blob approach exists specifically because
`Snapshot` is a complex, nested, enum-based value that's awkward to flatten into columns; none of that
applies here. Typed columns let each field validate and fall back independently (AC-04b), and the
migration adds one column set rather than introducing a second serialization boundary the store has
never used for anything this simple.

## Consequences

**Positive**
- Per-field fallback (AC-04b) is a direct column read/write, not a decode-then-patch-then-reencode of a
  blob.
- Matches the simpler of the two existing precedents; no new serialization pattern introduced.

**Negative**
- Six columns instead of one — marginally more schema surface than a blob, though trivial at this
  field count.

**Neutral**
- If a future settings feature (e.g. per-preset custom profiles) needs a genuinely nested shape, that
  decision will face this same fork again and may reasonably choose differently.

## Links

- Spec: [[../spec.md]] (AC-04b, US-03)
- SAD: [[../sad.md]] §5
- Related ADR: [[0002-extend-session-persistence-coordinator-for-settings]]
