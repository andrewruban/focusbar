---
id: T12
title: "Settings: \"Notifications & Sound\" section (mute toggle + permission notice)"
layer: "ui"
deps: ["T4", "T6"]
acs: ["AC-10", "AC-11"]
files_hint: ["App/FocusBar/Settings/SettingsView.swift"]
owner: "Andrii R"
estimate: "S"
status: "todo"
---

# T12 — Settings: "Notifications & Sound" section (mute toggle + permission notice)

## Why

Derives from [spec AC-10/AC-11](../spec.md) and [sad §4/§8](../sad.md) — the settings home this
feature introduces (`settings-presets` explicitly fenced notification/sound preferences out of its
own scope).

## What

A new section in `SettingsView` with a mute `Toggle` (bound to
`SessionEnrichmentStoring.saveSoundMuted`) and a status line stating whether notifications are on,
and if off, how to turn them on via System Settings.

## Definition of Done

- [ ] Toggling mute persists and is reflected on reopen
- [ ] The permission-declined state renders the guidance text
- [ ] lint + vet clean

## Notes

Shares `SettingsView.swift` with T11 — overlapping `files_hint`, serialized lane.
