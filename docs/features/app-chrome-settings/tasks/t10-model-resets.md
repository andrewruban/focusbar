---
id: T10
title: "Add resetToFirstLaunch to the settings, sound, worklog and note-prompt models"
layer: "app"
deps: ["T3"]
acs: ["AC-09", "AC-15"]
files_hint: ["App/FocusBar/Settings/SettingsController.swift", "App/FocusBar/Settings/SettingsView.swift", "App/FocusBar/Settings/NotificationSoundSettingsModel.swift", "App/FocusBar/Settings/WorklogSettingsModel.swift", "App/FocusBar/Popover/NotePromptModel.swift", "App/FocusBarTests/FirstLaunchResetTests.swift"]
owner: "Andrii R"
estimate: "M"
status: "todo"
---

# T10 — Add resetToFirstLaunch to the settings, sound, worklog and note-prompt models

## Why

Every live owner of stored state resets itself in place ([adr/0004](../adr/0004-re-seed-the-first-launch-state-in-place.md)).

## What

`resetToFirstLaunch()` on `SettingsController` (replacing staged edits), `SettingsFormModel` (via `resyncFromController()`), `NotificationSoundSettingsModel`, `WorklogSettingsModel` and `NotePromptModel` (clearing the boundary pair and the establishment memo, then establishing again).

## Definition of Done

- [ ] Staged rhythm edits replaced and the field text shows the default preset
- [ ] A close after the reset commits the default, not the old edit
- [ ] Note-prompt: a second establishment runs after the reset
- [ ] `make vet && make test` green

## Notes

Re-read `NotePromptModel`'s per-instance guard doc (round 5, R5-F1) before changing it.
