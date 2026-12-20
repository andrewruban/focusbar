---
status: Accepted
owner: "Andrii R"
reviewers: []
updated_at: "2026-12-20"
feature_size: "M"
ticket: "first-run-onboarding"
---

# 0003 — Apply only changed choices, against the opening snapshot, through the settings owners

- **Status:** Accepted
- **Date:** 2026-12-20
- **Deciders:** the SAD's author, under the owner's standing instruction of 2026-12-17 to take the
  recommended option. Not individually reviewed by the owner (Andrii R).

## Context

The spec fixes the semantics: Start applies each choice whose value at Start differs from the value
the welcome showed when it opened, and only those (AC-02); Skip applies nothing (AC-03); a change
made meanwhile in the settings window is kept unless the same choice changed in the welcome, and
unsaved settings-window rhythm edits give way to a preset changed in the welcome (AC-12); open at
login is asked only when the switch differs from both the opening and the current macOS state (AC-05).
What the spec leaves open is the path each write takes. The settings window drives every one of these
settings through a live owner: `SettingsController` (staging, commit through
`AppComposition.settingsCommit`, which commits through the coordinator and applies to the engine),
`AppChromeSettingsModel` (Dock icon, open at login, its refusal message) and
`GlobalShortcutsSettingsModel` (the switch, claiming and releasing).

## Decision drivers

- Spec AC-02, AC-05, AC-11, AC-12; "the same setting the settings window shows" (spec §1).
- Spec §6: 0 writes of an unchanged choice; every changed choice in effect ≤ 1 s from Start.
- An open settings window must show the values now in effect without a refresh of its own.

## Considered options

1. **Through the owners.** `WelcomeModel` snapshots the values when it opens and, on Start, calls the
   owner for each changed choice: the rhythm commit path the settings window uses (with the four
   staged numbers replaced in `SettingsController` only when an open settings window holds unsaved
   rhythm edits), `AppChromeSettingsModel.setDockIconVisible` / `setOpenAtLogin`,
   `GlobalShortcutsSettingsModel.setOn`.
2. **Through the lower-level ports** — `SessionPersistenceCoordinator.commitSettings`, the
   preference store, the login item and the shortcut controller directly. Fewer objects in the
   welcome's graph, but the owners would not know: the Dock presentation would not be applied (the
   model's `onDockIconChange` is what re-applies it), an open settings window would show stale
   values, and the login refusal message would have no home.

## Decision outcome

**Chosen:** Option 1. Every write goes through the code path the settings window has already proven,
so refusal messages, notices, the engine's rhythm and the reset's re-seed all see the same state,
and the coordinator stays the only path to the store.

## Consequences

**Positive**
- No second implementation of any setting.

**Negative**
- The welcome does not follow changes made elsewhere while it is open (spec AC-12 states this).
- Unsaved settings-window edits other than the four rhythm numbers stay staged; the window saves
  them when it closes, as it would have.

## Links

- Spec: [[../spec.md]] AC-02, AC-03, AC-05, AC-11, AC-12
- SAD: [[../sad.md]] §4 (choice 3), §11
