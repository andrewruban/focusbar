---
id: T11
title: "Recent-task history management UI (per-item removal)"
layer: "ui"
deps: ["T2"]
acs: ["AC-05"]
files_hint: ["App/FocusBar/Settings/SettingsView.swift"]
owner: "Andrii R"
estimate: "S"
status: "todo"
---

# T11 — Recent-task history management UI (per-item removal)

## Why

Derives from [spec AC-05](../spec.md) and [sad §6 Flow H](../sad.md) — per-item removal is
committed for v1 (not a clear-all-only default); the trailing "×" affordance matches
`SettingsView`'s existing `.borderless` preset-picker convention (sad §11's resolved OQ).

## What

A history list (in the Settings window) showing each `StoredRecentTask` entry with a trailing "×"
button calling `SessionEnrichmentStoring.removeTaskName(_:)`.

## Definition of Done

- [ ] A test proves removing one entry leaves the other 19 and every recorded session's title
      untouched
- [ ] lint + vet clean

## Notes

Shares `SettingsView.swift` with T12 — overlapping `files_hint`, serialized lane.
