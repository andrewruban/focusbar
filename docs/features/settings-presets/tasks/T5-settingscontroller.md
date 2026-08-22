---
id: T5
title: "SettingsController: staged edits, commit-on-close, preset selection"
layer: "app"
deps: ["T2", "T3", "T4"]
acs: ["AC-01", "AC-02", "AC-05"]
files_hint: ["App/FocusBar/Settings/SettingsController.swift", "App/FocusBarTests/SettingsControllerTests.swift"]
owner: "Tech Lead"
estimate: "L"
status: "todo"
---

# T5 — SettingsController: staged edits, commit-on-close, preset selection

## Why

Derives from [sad.md §5](../sad.md) (`SettingsController` holds the current rhythm in memory,
main-actor, mirroring `SessionController`) and [sad.md §12 glossary](../sad.md) "Commit-on-close":
settings-window edits become durable together when the window closes, not per keystroke.

## What

`App/FocusBar/Settings/SettingsController.swift` — an `@Observable`, main-actor type that:

- Loads the stored rhythm at construction (via `SettingsStoring`, T2/T3) or falls back to Deep Work
  if none is stored yet.
- Holds staged, in-memory edits to the four numbers and two toggles, exposing the T4-derived active
  preset / Custom label live as fields change.
- Selecting a preset (T4) adopts its four numbers immediately in memory; the two toggles are left
  exactly as they were (AC-01).
- Commits the staged rhythm via `SettingsStoring.saveSettings(_:)` exactly once when told to (the
  window-close hook, T12 calls this) — never per keystroke.

## Definition of Done

- [ ] Unit test (mock `SettingsStoring`): selecting a preset updates the four numbers and active-preset
      label immediately, toggles unchanged (AC-01).
- [ ] Unit test: a sequence of field edits triggers zero store calls until commit is invoked, then
      exactly one (commit-on-close).
- [ ] Unit test: constructing against a store that already has a row exposes that rhythm unchanged,
      no re-entry required (AC-02).
- [ ] Unit test: editing back to a preset's exact numbers from a Custom state shows that preset active
      again (AC-05).
- [ ] lint + vet clean.

## Notes

Buildable and testable against a mock `SettingsStoring` — does not require T3 to be finished, only
started (they can run in parallel; both block on T2). T9/T11/T12 build on this controller.
