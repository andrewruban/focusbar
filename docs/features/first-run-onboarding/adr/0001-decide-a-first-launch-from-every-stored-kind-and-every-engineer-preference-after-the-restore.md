---
status: Accepted
owner: "Andrii R"
reviewers: []
updated_at: "2026-12-20"
feature_size: "M"
ticket: "first-run-onboarding"
---

# 0001 — Decide a first launch from every stored kind and every Engineer preference, after the restore

- **Status:** Accepted
- **Date:** 2026-12-20
- **Deciders:** the SAD's author, under the owner's standing instruction of 2026-12-17 to take the
  recommended option. Not individually reviewed by the owner (Andrii R).

## Context

The welcome opens only on a first launch (spec AC-06, AC-13): a launch that can reach its stored
data and finds no local data and no welcome record. Nothing in FocusBar records "has launched
before". An Engineer upgrading from `v0.6.0` has no welcome record but may have history, a custom
rhythm or a Dock preference; one who changed only a preference has no row in the store at all. A
fresh install writes nothing to the store at launch (`loadSettingsAtLaunch` treats "no row" as a
fresh install; `restore()` returns without writing when there is no snapshot), but it does write
the note-prompt bookkeeping into the preferences domain.

## Decision drivers

- Spec AC-06: any local data, even a value saved back to its default, means not a first launch;
  launch bookkeeping does not count; an unreachable store is never a first launch.
- Spec AC-13: an upgrader is never shown the welcome and never has a setting changed.
- Spec §6: ≤ 20 ms p95 from the restore returning to the decision, the store read off the main
  thread.
- The kinds a reset removes are already listed once, from the schema (`LocalDataStore.currentModels`).

## Considered options

1. **Three facts after the restore** — the store opened durably; it holds no row of any kind of the
   current schema (one `fetchCount` with a limit of one per kind, through
   `SessionPersistenceCoordinator`); the preferences domain holds no welcome record and no key of
   `FocusBarPreferenceKeys.all` other than the note-prompt bookkeeping. A pure function decides.
2. **A "has launched" flag written on every launch** — shows the welcome to every upgrader, who has
   no flag yet, and overwrites nothing only by luck.
3. **Recorded sessions only** — misses an Engineer who changed settings but recorded nothing, and
   one whose only trace is a preference.

## Decision outcome

**Chosen:** Option 1. It is the only option that follows the spec's definition of local data, and it
reuses the schema's own list, so a kind added later counts without this code changing. Reading
after the restore means a session to restore is already known; reading through the coordinator
keeps the store's single path.

## Consequences

**Positive**
- Upgraders are recognised by what they have, not by a flag they never had.
- One pure function, tested over the whole launch-state matrix (spec §6).

**Negative**
- One more store read per launch; bounded by the §6 benchmark.
- A preference key added later must be classified: Engineer preference (counts) or bookkeeping
  (does not). The decision's test enumerates `FocusBarPreferenceKeys.all`, so an unclassified key
  fails it.

**Neutral**
- A store read that throws counts as not reachable: nothing shown, nothing recorded.

## Links

- Spec: [[../spec.md]] AC-06, AC-13, §6
- SAD: [[../sad.md]] §4 (choice 1), §5
- `app-chrome-settings` ADR-0002 (the schema-derived kind list)
