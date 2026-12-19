---
id: T10
title: "Add resetToFirstLaunch to the settings, sound, worklog and note-prompt models"
layer: "app"
deps: ["T3"]
acs: ["AC-09", "AC-15"]
files_hint: ["App/FocusBar/Settings/SettingsController.swift", "App/FocusBar/Settings/SettingsView.swift", "App/FocusBar/Settings/NotificationSoundSettingsModel.swift", "App/FocusBar/Settings/WorklogSettingsModel.swift", "App/FocusBar/Popover/NotePromptModel.swift", "App/FocusBarTests/FirstLaunchResetTests.swift"]
owner: "Andrii R"
estimate: "M"
status: "done"
---

# T10 — Add resetToFirstLaunch to the settings, sound, worklog and note-prompt models

## Why

Every live owner of stored state resets itself in place ([adr/0004](../adr/0004-re-seed-the-first-launch-state-in-place.md)).

## What

`resetToFirstLaunch()` on `SettingsController` (replacing staged edits), `SettingsFormModel` (via `resyncFromController()`), `NotificationSoundSettingsModel`, `WorklogSettingsModel` and `NotePromptModel` (clearing the boundary pair and the establishment memo, then establishing again).

## Definition of Done

- [x] Staged rhythm edits replaced and the field text shows the default preset
- [x] A close after the reset commits the default, not the old edit
- [x] Note-prompt: a second establishment runs after the reset
- [x] `make vet && make test` green

## Notes

Re-read `NotePromptModel`'s per-instance guard doc (round 5, R5-F1) before changing it.

## Outcome

- `SettingsController.resetToFirstLaunch(to:)` takes the first-launch rhythm as a required argument;
  `SessionPersistenceCoordinator.firstLaunchSettings` names the value `loadSettingsAtLaunch()` already
  falls back to (a test pins them equal and Deep Work). `SettingsFormModel` needed no change: its
  existing `resyncFromController()` replaces the field text.
- `NotificationSoundSettingsModel` and `WorklogSettingsModel` re-read the emptied store.
- `NotePromptModel.resetToFirstLaunch()` clears the pair through its own boundary store, clears the
  per-instance memo after awaiting it, and establishes again — through the same instance, so the
  R5-F1 "one production model" rule is untouched.
- Gate: app bundle 857 tests, 856 passed, 1 skipped (pre-existing), 0 failed.
