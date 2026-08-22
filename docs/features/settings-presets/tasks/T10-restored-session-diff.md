---
id: T10
title: "SessionController: expose which restored-segment values differ from the stored rhythm"
layer: "app"
deps: ["T7", "T9"]
acs: ["AC-09"]
files_hint: ["App/FocusBar/Session/SessionController.swift", "App/FocusBarTests/SessionControllerTests.swift"]
owner: "Tech Lead"
estimate: "S"
status: "todo"
---

# T10 — Expose which restored-segment values differ from the stored rhythm

## Why

Derives from [spec AC-09](../spec.md) and [sad.md §6](../sad.md), "A restored session crosses a
rhythm change": after a rhythm change while a session was interrupted, the restored segment keeps
running on the durations/threshold it began with — the Engineer must be shown which of those differ
from the now-current stored rhythm, with auto-start **excluded** since it was never frozen into the
interrupted session.

## What

`SessionController.swift` — after `reconcile` restores a snapshot (`snapshot.latched`), compare its
four latched values against the current `SettingsController` rhythm and expose the differing subset
(never auto-start) as observable state for the UI (T13) to render.

## Definition of Done

- [ ] Unit test: a restored snapshot whose latched focus duration differs from the current stored
      rhythm exposes exactly that field as differing; unrelated fields exposed as matching.
- [ ] Unit test: a rhythm change to `autoStartEnabled` between interruption and restore is **never**
      listed as a differing value (AC-09's explicit exclusion).
- [ ] Unit test: a restore where nothing changed exposes an empty differing set.
- [ ] lint + vet clean.

## Notes

Pure comparison logic layered on T7 (coordinator restore) and T9 (live rhythm access) — no new
persistence or engine call.
