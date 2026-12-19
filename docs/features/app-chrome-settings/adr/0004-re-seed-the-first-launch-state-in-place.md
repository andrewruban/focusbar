---
status: Accepted
owner: "Andrii R"
reviewers: []
updated_at: "2026-12-19"
feature_size: "M"
ticket: "app-chrome-settings"
---

# 0004 — Re-seed the first-launch state in place by reloading each live model, not by relaunching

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

- Spec AC-09, AC-15.
- The launch path already builds every one of these from an empty store (`loadSettingsAtLaunch`
  returns the default preset when nothing is stored; each model refreshes from its store).
- A relaunch would pass through `applicationShouldTerminate` and the exit flush, which writes a
  snapshot — into the store just emptied.

## Considered options

1. **Re-seed in place.** A `resetToFirstLaunch` step on each live owner of state, called from one
   fixed list by the reset sequence: the coordinator clears its in-memory notices, counters and
   unsaved-name memory and bumps `storeRevision`; the settings side applies the default rhythm to
   `SessionController` and `SettingsController`, replacing staged edits; the sound, worklog and
   recent-task models refresh; the note-prompt boundary is cleared and established again against
   the empty history; the app-chrome model reloads its defaults, which re-applies the agent
   presentation and the default title format.
2. **Relaunch the process** after the reset.

## Decision outcome

**Chosen:** Option 1. Option 2 contradicts AC-09's wording and would have to bypass the exit flush
to keep the store empty, weakening the ⌘Q path every earlier feature hardened.

## Consequences

**Positive**
- Every reload reuses a path the launch already exercises.

**Negative**
- The list of owners is a list someone must keep complete. A future model holding stored state that
  is not on it would show stale values after a reset. Mitigation: the reset test asserts the
  observable first-launch state of every surface AC-09 names, so a missing owner fails a named
  assertion rather than going unnoticed.

**Neutral**
- The window frame and the status item's position are macOS's own memory and are deliberately not
  re-seeded (spec CONTEXT, "Local data").

## Links

- Spec: [[../spec.md]] AC-09, AC-15
- SAD: [[../sad.md]] §4 (choice 4), §5
- Related ADR: [[0003-reset-in-a-fixed-order-behind-a-session-start-latch]]
