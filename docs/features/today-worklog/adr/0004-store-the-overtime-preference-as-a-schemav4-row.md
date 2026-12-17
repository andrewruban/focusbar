---
status: Accepted
owner: "Andrii R"
reviewers: []
updated_at: "2026-12-17"
feature_size: "M"
ticket: "today-worklog"
---

# 0004 — Store the overtime-as-focus preference as a SchemaV4 row behind SessionEnrichmentStoring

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
`SessionEnrichmentStoring` and saved via the coordinator's `performEnrichmentWrite`.

## Decision drivers

- Spec AC-16: the choice persists and takes effect without a restart.
- Spec §6: the setting write completes in ≤ 50 ms p95.
- `CLAUDE.md`: a write that bypasses the coordinator is a failure nothing counts.
- Spec §3: the feature is otherwise a reader; the write side should be as small as it can be.

## Considered options

1. **A new fixed-id model, `StoredWorklogPreference`, in a lightweight `SchemaV4` stage**, with
   `loadOvertimeCountsAsFocus()` and `saveOvertimeCountsAsFocus(_:)` added to
   `SessionEnrichmentStoring`.
2. **`UserDefaults`**, as `NotePromptBoundaryStoring` already uses — no schema stage at all.
3. **A second column on `StoredNotificationSoundPreference`** — no new model, still a schema stage.

## Decision outcome

**Chosen:** Option 1. It keeps every user-visible setting in the one store, behind the one
coordinator path that counts failures and knows when the store is not durable, and it repeats a
migration shape that has already shipped twice. Option 2 is cheaper but creates a second home for
settings that the failure accounting cannot see; option 3 saves one model by filing a worklog
preference under a notification-sound row.

A missing row reads as `true`, so an install that has never saved the preference counts overtime as
focus time (spec AC-14).

## Consequences

**Positive**
- The settings model for this preference copies `NotificationSoundSettingsModel`'s mute path: read
  directly, write through the coordinator, show the new value only when the write saved.
- A failed write surfaces through the existing `enrichmentWriteFailure` notice.

**Negative**
- A schema stage for one boolean: `SchemaV4`, a migration test from a `SchemaV3` store, and an
  on-disk store that older builds cannot open after the upgrade.
- `SessionEnrichmentStoring` gains two methods, so every conformer must implement them —
  `SessionEnrichmentStore`, `SpySessionEnrichmentStoring`, `NoOpSessionEnrichmentStoring`. The port
  has no defaults by design, so the compiler finds all three.
- The port's name describes it less well with each preference added to it.

**Neutral**
- The exact model shape and the migration files are the `data-model` stage's output.

## Links

- Spec: [[../spec.md]] US-04; AC-14, AC-15, AC-16; §8 (preference storage)
- SAD: [[../sad.md]] §4
- Related ADR: `docs/features/session-flow/adr/0002-single-session-enrichment-storing-port.md`
