---
id: T11
title: "One-shot override stays one-shot"
layer: "app"
deps: ["T5"]
acs: ["AC-08"]
files_hint: ["App/FocusBar/Session/SessionController.swift", "App/FocusBarTests/SessionControllerTests.swift"]
owner: "Tech Lead"
estimate: "M"
status: "todo"
---

# T11 — One-shot override stays one-shot

## Why

Derives from [spec AC-08](../spec.md) and [sad.md §6](../sad.md), "Run one focus at a different
length": the existing pre-start focus-length picker (`menu-bar-mvp`) already lets the Engineer start
one focus at a different length; this feature must guarantee that override never rewrites the stored
rhythm and never carries into the next focus.

## What

`SessionController.swift`: when the pre-start picker supplies an overridden duration, pass it
straight to `engine.start(settings:title:)` for that one call only — the `AppSettings` used for that
`start` is a copy of the current stored rhythm with only `focusDuration` swapped, never written back
to `SettingsController`/the store. After that focus completes, the next `startNext()`/picker offer
must read the stored duration again, not the override.

## Definition of Done

- [ ] Unit test: starting a focus with an overridden duration does not call
      `SettingsStoring.saveSettings` and does not change `SettingsController`'s in-memory rhythm.
- [ ] Unit test: the completed-session record for the overridden focus reports the overridden length
      as planned.
- [ ] Unit test: the next `startNext()` call (or the picker's next offer) uses the stored focus
      duration, not the prior override.
- [ ] lint + vet clean.

## Notes

No `FocusCore` change — `TimerEngine.start(settings:title:)` already accepts an arbitrary
`AppSettings` per call; this task only ensures the app layer builds that one-shot value correctly and
never persists it.
