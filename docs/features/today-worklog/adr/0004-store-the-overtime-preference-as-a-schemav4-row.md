---
status: Accepted
owner: "Andrii R"
reviewers: []
updated_at: "2026-12-17"
feature_size: "M"
ticket: "today-worklog"
---

# 0004 — Store the overtime-as-focus preference as a SchemaV4 row behind its own WorklogPreferenceStoring port

- **Status:** Accepted
- **Date:** 2026-12-17
- **Deciders:** the SAD's author, under the owner's standing instruction of 2026-12-17 to take the
  recommended option. Not individually reviewed by the owner (Andrii R).

## Context

The overtime-as-focus setting (spec US-04, `focusbar_v1_plan.md` R4) is one boolean, on by default,
that changes how the focus-time total is computed and nothing else. It must survive a relaunch
(spec AC-16). The engine never reads it, so it cannot go into `AppSettings`, which is part of the
frozen `FocusCore` contract. The closest precedent is the sound-mute preference:
`StoredNotificationSoundPreference`, a fixed-id row added in `SchemaV3`, read and written through
`SessionEnrichmentStoring` and saved via the coordinator's `performEnrichmentWrite`. That port now
has 18 conformers — the adapter, one production no-op and 16 test doubles — and no default
implementations, by design.

## Decision drivers

- Spec AC-16: the choice persists and takes effect without a restart.
- Spec §6: the setting write completes in ≤ 50 ms p95.
- `CLAUDE.md`: a write that bypasses the coordinator is a failure nothing counts.
- Spec §3: the feature is otherwise a reader; the write side should be as small as it can be.

## Considered options

1. **A new fixed-id model, `StoredWorklogPreference`, in a lightweight `SchemaV4` stage, behind a
   new two-method port `WorklogPreferenceStoring`** implemented by `WorklogStore`.
2. **The same row, behind two new methods on `SessionEnrichmentStoring`** — follows `session-flow`
   ADR-0002's single port, at the price of adding two stub methods to each of 17 conformers that
   have nothing to do with the worklog.
3. **`UserDefaults`**, as `NotePromptBoundaryStoring` already uses — no schema stage at all.
4. **A second column on `StoredNotificationSoundPreference`** — no new model, still a schema stage.

## Decision outcome

**Chosen:** Option 1. Keeping the preference in the store, written through the coordinator, keeps
every user-visible setting behind the one path that counts failures and knows when the store is not
durable, and repeats a migration shape that has already shipped twice. A port of its own costs one
small protocol and spares 17 unrelated types a change. Option 3 is cheaper still but creates a second
home for settings that the failure accounting cannot see; option 4 files a worklog preference under
a notification-sound row.

- `WorklogPreferenceStoring` — `loadOvertimeCountsAsFocus() async throws -> Bool` and
  `saveOvertimeCountsAsFocus(_:) async throws`. No default implementations.
- A missing row reads as `true`, so an install that has never saved the preference counts overtime
  as focus time (spec AC-14).
- The write runs inside the coordinator's `performEnrichmentWrite` under a new write kind, so a
  failure is counted and raises the existing `enrichmentWriteFailure` notice.

## Consequences

**Positive**
- No existing port, conformer or test double changes.
- The settings model for this preference follows `NotificationSoundSettingsModel`'s mute path in
  shape — show the new value only when the write saved — while reading through the coordinator.

**Negative**
- A schema stage for one boolean: `SchemaV4`, a migration test from a `SchemaV3` store, and an
  on-disk store that older builds cannot open after the upgrade.
- This departs from `session-flow` ADR-0002's single enrichment port: preferences the engine never
  consults now sit behind two ports. That ADR is not superseded — it still governs notes, task
  history and sound mute.
- `performEnrichmentWrite` returns "saved" when no enrichment store is configured
  (`session-flow` spec §8). The preference write must not inherit that guard: its store is a
  required dependency (ADR-0002).

**Neutral**
- The exact model shape and the migration files are the `data-model` stage's output.

## Links

- Spec: [[../spec.md]] US-04; AC-14, AC-15, AC-16; §8 (preference storage)
- SAD: [[../sad.md]] §4
- Related ADR: [[0002-let-the-coordinator-read-the-day-and-judge-its-completeness]];
  `docs/features/session-flow/adr/0002-single-session-enrichment-storing-port.md`
