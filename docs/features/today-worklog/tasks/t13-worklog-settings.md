---
id: T13
title: "Add the Worklog settings section with the overtime-as-focus toggle"
layer: "ui"
deps: ["T7"]
acs: ["AC-15", "AC-16"]
files_hint: ["App/FocusBar/Settings/WorklogSettingsModel.swift", "App/FocusBar/Settings/WorklogSectionView.swift", "App/FocusBar/Settings/SettingsView.swift", "App/FocusBar/FocusBarApp.swift", "App/FocusBarTests/WorklogSettingsTests.swift"]
owner: "Andrii R"
estimate: "S"
status: "done"
---

# T13 — Add the Worklog settings section with the overtime-as-focus toggle

## Why

[spec US-04](../spec.md); [sad §6](../sad.md), "The Engineer changes the overtime-as-focus setting".

## What

`WorklogSettingsModel` and a section view shaped like `NotificationSoundSettingsModel` and `NotificationSoundSectionView`, which it reuses as the pattern; composition.

## Definition of Done

- [ ] Toggle reflects the stored value on open
- [ ] Change saves through the coordinator
- [ ] Failed save: toggle returns to the stored value, existing notice raised
- [ ] `make vet && make test` green

## Notes

Can run in parallel with T9–T11.
