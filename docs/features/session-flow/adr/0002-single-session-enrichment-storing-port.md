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
a sound-mute preference (AC-11). None of the three are consumed by `TimerEngine`. Spec §3's Non-goal
only forbids *engine*-side changes (a new `TimerEngine` command, a new `FocusSession` field) — it
explicitly permits "the same kind of persistent-store extension `settings-presets` already
established," and spec §8's own OQ2 defaults to exactly that: extending the `SessionStoring` port
with a new method, mirroring how `settings-presets` added four `PendingNotice` cases. This ADR
**overrides that spec default** — the port-extension path remains a real, legitimate alternative, not
one excluded by any constraint; the decision below is a deliberate design-stage judgment call, not a
constraint-driven exclusion.

## Decision drivers

- Frozen-contract cohesion: `SessionStoring` is the completed-session log the engine's commands
  drive; `SettingsStoring`'s `AppSettings` is explicitly "the six fields the engine latches." Neither
  note/history/mute overlaps that vocabulary — bolting them on would widen a narrowly-scoped port
  for state the port's own name doesn't describe.
- sad §2 hard constraint: `SchemaV3` may only add new `@Model` types — reinforces new-adapter
  territory (though this alone doesn't force a *new port*, only a new table).
- The existing `settings-presets` precedent: one feature introduced exactly one new port
  (`SettingsStoring`) for its whole persisted surface, even though its two sub-concerns (rhythm
  numbers vs. toggles) were conceptually distinct too.

## Considered options

1. **One new port, `SessionEnrichmentStoring`**, covering all three: `attachNote(_:to:)`,
   `recentTaskNames()` / `recordTaskName(_:)` / `removeTaskName(_:)`, `loadSoundMuted()` /
   `saveSoundMuted(_:)`. One new `FocusData` adapter implements it, sharing the existing physical
   `ModelContainer`.
2. **Two new ports** — `SessionAnnotationStoring` (note + history) and
   `NotificationSoundPreferencesStoring` (mute). More semantically separated; more new-module surface
   for an already-M-sized feature.
3. **Extend `SessionStoring` with a new method** — **spec §8 OQ2's own stated default**, mirroring
   `settings-presets`' four `PendingNotice` additions. A real, legitimate alternative: the port would
   grow one method but stay a single abstraction the app already depends on.

## Decision outcome

**Chosen:** Option 1, **overriding spec §8 OQ2's stated default (Option 3)**. Rationale: `PendingNotice`
is a *notification-kind enum* `settings-presets` extended because a notice is inherently one closed
vocabulary regardless of which feature raises it; `SessionStoring` is a *narrowly-named persistence
port* for the completed-session log specifically, and note/history/mute are not sessions — extending
it would make its name stop matching its contents. One new, cohesively-scoped port (all three are
this feature's own new app-layer state, none pre-existing, none shared today) keeps `SessionStoring`
honestly scoped and costs exactly one new port + one new adapter, consistent with the feature's `M`
classification.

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
- By the same reasoning ADR-0003 applies to notification/sound (the engine never consults this
  either), the protocol is declared in `Packages/FocusData/Sources/FocusData/`, not
  `FocusCore/Ports/` — unlike `Clock`/`SessionStoring`/`SettingsStoring`, which sit in `FocusCore`
  precisely because the engine's own vocabulary (or its constructor) touches them.

**Neutral**
- Splitting into two ports later (Option 2) remains straightforward if a future feature adds enough
  additional preferences that the grouping stops reading as cohesive — no data migration is implied,
  only a protocol split.

## Links

- Spec: [[../spec.md]]
- SAD: [[../sad.md]] §4, §5
- Related ADR: [[0003-app-layer-protocols-for-notification-sound]]
