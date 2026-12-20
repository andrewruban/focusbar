---
status: Accepted
owner: "Andrii R"
reviewers: []
updated_at: "2026-12-20"
feature_size: "M"
ticket: "first-run-onboarding"
---

# 0001 — Decide a first launch after the restore, from records, the restored state and Engineer preferences

- **Status:** Accepted
- **Date:** 2026-12-20
- **Deciders:** the SAD's author, under the owner's standing instruction of 2026-12-17 to take the
  recommended option. Not individually reviewed by the owner (Andrii R).

## Context

The welcome opens only on a first launch (spec AC-06, AC-13): a launch that can reach its stored
data and finds no local data and no welcome record. Nothing in FocusBar records "has launched
before". What a fresh install leaves behind is not "nothing":
- at launch it writes nothing to the store (`loadSettingsAtLaunch` reads "no row yet" as a fresh
  install; `restore()` returns without writing when there is no snapshot), but it writes the
  note-prompt bookkeeping into the preferences domain (`NotePromptModel.establishBoundaryIfNeeded`);
- at every quit, idle included, `SessionPersistenceCoordinator.flushBeforeExit` saves a live
  snapshot, so after the first quit the store always holds a `StoredLiveSnapshot` row;
- the preference getters cannot tell "never set" from "set back to the default"
  (`showsDockIcon` reads absent as `false`, `globalShortcutsEnabled` as `true`).

An Engineer upgrading from `v0.6.0` has no welcome record but may have history, a custom rhythm or
only a Dock preference.

## Decision drivers

- Spec AC-06: any local data, even a value saved back to its default, means not a first launch;
  launch bookkeeping does not count; an unreachable store is never a first launch; a welcome left
  open at quit comes back if the Engineer recorded or changed nothing.
- Spec AC-13: an upgrader is never shown the welcome and never has a setting changed.
- Spec §6: ≤ 20 ms p95 from the restore returning to the decision; the store read off the main
  thread.

## Considered options

1. **A separate decision after the restore, from five facts.** The store was opened durably
   (`SessionPersistenceCoordinator.canReachStoredData`); it holds a record of any kind of the current
   schema other than the live snapshot (`LocalDataResetting.holdsAnyRecord()`, one limited count per
   kind of `LocalDataStore.currentModels`, through the coordinator); the restore left the timer
   somewhere other than idle (a session to restore, read from `SessionController.state`); the
   preferences domain holds a key of `FocusBarPreferenceKeys.all` other than the note-prompt
   bookkeeping and the welcome record (`AppChromePreferenceStoring.holdsAnyEngineerPreference`, a
   presence check, not a value check); the welcome record is set. A pure `FirstLaunchDecision`
   combines them.
2. **Decide inside `restore()`** and hand the answer back with the restore — the restore already
   reads the snapshot, so "a session to restore" would come free; but it couples the coordinator's
   most intricate path to a UI concern and gives it a second caller's contract to keep.
3. **Count every row, the live snapshot included.** Simpler, but every launch after the first quit
   finds the snapshot `flushBeforeExit` wrote, so a welcome left open at quit could never come back
   (spec AC-06) and the decision would depend on whether the last launch quit cleanly.

## Decision outcome

**Chosen:** Option 1. It follows the spec's definition of local data, treats the two things FocusBar
writes on its own — the note-prompt bookkeeping and the quit's idle snapshot — as bookkeeping, and
keeps the restore and the store's single path untouched. The kinds come from the schema's own list,
so a kind added later counts without this code changing.

## Consequences

**Positive**
- Upgraders are recognised by what they have, not by a flag they never had.
- One pure function, tested over the whole launch-state matrix (spec §6).

**Negative**
- One more store read per launch; bounded by the §6 benchmark.
- A preference key added later must be classified as an Engineer preference or bookkeeping; the
  decision's test enumerates `FocusBarPreferenceKeys.all`, so an unclassified key fails it.
- Closing the settings window saves the rhythm shown in it even when unchanged
  (`SettingsController.commitOnClose`), so an Engineer who only opened and closed it is no longer on
  a first launch. Accepted: spec AC-06 counts a value saved back to its default.

**Neutral**
- A store read that throws counts as not reachable: nothing shown, nothing recorded.
- A live snapshot that carries a pending notice but an idle state counts as bookkeeping; the notice
  itself is shown as before.

## Links

- Spec: [[../spec.md]] AC-06, AC-13, §6
- SAD: [[../sad.md]] §4 (choice 1), §5
- `app-chrome-settings` ADR-0002 (the schema-derived kind list)
