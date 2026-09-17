---
status: Accepted
owner: "Andrii R"
reviewers: []
updated_at: "2026-09-17"
feature_size: "M"
ticket: "session-flow"
---

# 0002 — Single SessionEnrichmentStoring port for note, history, and mute

- **Status:** Accepted
- **Date:** 2026-09-17
- **Deciders:** Architect + Andrii R (Socratic walk)

## Context

Three new pieces of state need durable storage: a post-session note (attached after a `FocusSession`
is already recorded, spec AC-12/AC-13), a capped 20-entry recent-task-name history (AC-03/AC-04), and
a sound-mute preference (AC-11). None of the three are consumed by `TimerEngine` — the frozen
`SessionStoring` port is scoped to the completed-session log the engine's own commands drive, and
`SettingsStoring`'s `AppSettings` is explicitly "the six fields the engine latches," per its own doc
comment. Extending either frozen port would conflate engine-consumed state with pure app-layer
bookkeeping (spec §3 Non-goal: no engine API changes).

## Decision drivers

- spec §3 Non-goal: `SessionStoring`/`SettingsStoring` stay untouched.
- sad §2 hard constraint: `SchemaV3` may only add new `@Model` types — reinforces that this is
  new-port, new-adapter territory, not an extension of an existing one.
- The existing `settings-presets` precedent: one feature introduced exactly one new port
  (`SettingsStoring`) for its whole persisted surface (four rhythm numbers + two toggles), even
  though those are conceptually two different kinds of setting.

## Considered options

1. **One new port, `SessionEnrichmentStoring`**, covering all three: `attachNote(_:to:)`,
   `recentTaskNames()` / `recordTaskName(_:)` / `removeTaskName(_:)`, `loadSoundMuted()` /
   `saveSoundMuted(_:)`. One new `FocusData` adapter implements it, sharing the existing physical
   `ModelContainer`.
2. **Two new ports** — `SessionAnnotationStoring` (note + history, both "text tied to focus work")
   and `NotificationSoundPreferencesStoring` (mute, with room for future sound/notification
   preferences). More semantically separated; more new-module surface for an already-M-sized feature.
3. **Extend `SessionStoring`/`SettingsStoring` directly** — rejected outright by spec §3 Non-goal; not
   a legitimate alternative.

## Decision outcome

**Chosen:** Option 1. All three concerns are this feature's *own* new, cohesive slice of app state —
none pre-exists, none is shared with another feature today — so one port matches the
`settings-presets` precedent of "one feature, one new port" and keeps the new-module count to
exactly one port + one adapter, consistent with the feature's `M` classification (which counted
"new module + migration" as its dominant blast-radius signals, not "new module ×2").

## Consequences

**Positive**
- Exactly one new port, one new adapter, one new set of tests to write — the smallest surface that
  satisfies all three ACs.
- All three share one physical container, extending (not duplicating) the existing AC-12 "one
  container" invariant.

**Negative**
- The port's name and method list span three not-obviously-related concerns (a note, a history list,
  a boolean preference) — a reader meeting `SessionEnrichmentStoring` for the first time must read
  its doc comment to see why they're grouped.

**Neutral**
- Splitting into two ports later (Option 2) remains straightforward if a future feature adds enough
  additional preferences that the grouping stops reading as cohesive — no data migration is implied,
  only a protocol split.

## Links

- Spec: [[../spec.md]]
- SAD: [[../sad.md]] §4, §5
- Related ADR: [[0003-app-layer-protocols-for-notification-sound]]
