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

Start applies "each choice the Engineer changed — whose value at Start differs from the one the
welcome showed when it opened — and only those" (spec AC-02); Skip applies nothing (AC-03); a change
made meanwhile in the settings window is kept unless the same choice changed in the welcome (AC-12);
open at login is asked only when the switch differs from both the opening and the current macOS
state (AC-05). The settings window already owns each of these settings through live models:
`SettingsController` (staging, commit through `AppComposition.settingsCommit`),
`AppChromeSettingsModel` (Dock icon, open at login, with its refusal message) and
`GlobalShortcutsSettingsModel` (the switch).

## Decision drivers

- Spec AC-02, AC-03, AC-05, AC-11, AC-12.
- "The same setting the settings window shows" (spec §1, closing `app-chrome-settings` §8).
- Spec §6: 0 writes of an unchanged choice; every changed choice in effect ≤ 1 s from Start.

## Considered options

1. **Snapshot and diff** — `WelcomeModel` records the values in effect at open; Start applies each
   choice whose value differs, through the owner the settings window uses. For the rhythm it commits
   the committed settings with the preset's four numbers through the coordinator's commit path, and,
   if an open settings window holds unsaved rhythm edits, replaces its four staged numbers too.
2. **Controls that act at once**, like the settings window's switches — Skip would then have to undo
   them, and open at login would be asked the moment the switch moved.
3. **Write every value on Start** — rewrites an upgrader's or a settings-window change with the
   welcome's stale value (AC-12), and writes a default where nothing changed (§6's 0 writes).

## Decision outcome

**Chosen:** Option 1. It is the only option where Skip is trivially "nothing", where an unchanged
choice cannot be written, and where every write goes through the code path the settings window has
already proven, so refusal messages, notices and the reset's re-seed see the same state.

## Consequences

**Positive**
- No second implementation of any setting; the coordinator stays the only path to the store.

**Negative**
- The welcome does not follow changes made elsewhere while it is open (spec AC-12 states this).
- Unsaved settings-window edits other than the four rhythm numbers stay staged; the window saves
  them when it closes, as it would have.

## Links

- Spec: [[../spec.md]] AC-02, AC-03, AC-05, AC-11, AC-12
- SAD: [[../sad.md]] §4 (choice 3), §11
