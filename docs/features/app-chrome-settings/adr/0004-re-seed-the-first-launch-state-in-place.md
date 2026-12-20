---
status: Accepted
owner: "Andrii R"
reviewers: []
updated_at: "2026-12-19"
feature_size: "M"
ticket: "app-chrome-settings"
---

# 0004 — Re-seed the first-launch state in place by resetting each live model, not by rebuilding the launch wiring

- **Status:** Accepted
- **Date:** 2026-12-19
- **Deciders:** the SAD's author, under the owner's standing instruction of 2026-12-17 to take the
  recommended option. Not individually reviewed by the owner (Andrii R).

## Context

After the store and the preferences are cleared, the running app still holds the old values in
memory: the committed rhythm in `SessionController` and `SettingsController` (including staged,
uncommitted edits in an open settings window), the sound preference, the overtime-as-focus
preference, the recent-task names, the Today view, the note-prompt boundary, the coordinator's
pending notices and failure counters, and the presentation. Spec AC-09 asks for the first-launch
state "without being quit and opened again", and AC-15 for an open window to show the first-launch
values at once and never write the old edits back.

## Decision drivers

- Spec AC-09 (no relaunch), AC-15 (an open window shows the first-launch values and never writes
  the old edits back).
- The launch path already builds every one of these from an empty store (`loadSettingsAtLaunch`
  returns the default preset when nothing is stored; each model refreshes from its store).
- `SettingsFormModel` holds its own field text and re-syncs only when a reused window is shown;
  `SettingsController.commitOnClose()` fires its commit once on every close.

## Considered options

1. **Re-seed each owner in place.** A `resetToFirstLaunch` step on each live owner of state, called
   from one fixed list by the reset sequence: the coordinator clears its in-memory notices,
   counters and unsaved-name memory and bumps `storeRevision` (which `TodayModel` and the focus
   picker's recent names already follow); `SessionController` and `SettingsController` take the
   default rhythm, replacing staged edits, and `SettingsFormModel.resyncFromController()` replaces
   the field text on screen; the sound and worklog models refresh; `NotePromptModel` clears its
   boundary pair and its establishment memo and establishes the boundary against the empty history;
   the app-chrome model reloads its defaults, which re-applies the agent presentation and the
   default title format.
2. **Rebuild the launch tail.** Run the launch wiring again (`AppComposition.completeLaunchWiring`)
   to build fresh models, a fresh settings window and fresh popover content over the same
   coordinator and controller, and swap them in, closing the old window without its commit.

## Decision outcome

**Chosen:** Option 1. Option 2 reuses the most code but replaces objects that other objects hold
references to (the status item's popover content, the menu's open-settings action, the terminate
path's handle on the settings window), and closing the old window "without its commit" is a new
path through `SettingsWindowController`, which the ⌘Q work hardened over many review rounds.
Option 1 changes no ownership; its cost is a list to keep complete.

## Consequences

**Positive**
- Every reload reuses a path the launch already exercises, on objects that stay in place.

**Negative**
- The list of owners is a list someone must keep complete. A future model holding stored state
  that is not on it would show stale values after a reset. Mitigation: the reset test asserts the
  observable first-launch state of every surface AC-09 names, and closes an open settings window
  after the reset to prove nothing old is committed (AC-15).
- The re-seed writes the note-prompt boundary pair a first launch writes, so "no preference left"
  means none carried over from before the reset (SAD §10).

**Neutral**
- The window frame and the status item's position are macOS's own memory and are deliberately not
  re-seeded (spec CONTEXT, "Local data").

## Links

- Spec: [[../spec.md]] AC-09, AC-15
- SAD: [[../sad.md]] §4 (choice 4), §5
- Related ADR: [[0003-reset-in-a-fixed-order-behind-a-session-start-latch]]
