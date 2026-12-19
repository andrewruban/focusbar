---
id: T7
title: "Add AppChromeSettingsModel: format, Dock icon and open at login"
layer: "app"
deps: ["T3", "T4", "T5"]
acs: ["AC-01", "AC-02", "AC-03", "AC-04", "AC-05", "AC-07"]
files_hint: ["App/FocusBar/AppChrome/AppChromeSettingsModel.swift", "App/FocusBarTests/AppChromeSettingsModelTests.swift"]
owner: "Andrii R"
estimate: "M"
status: "done"
---

# T7 — Add AppChromeSettingsModel: format, Dock icon and open at login

## Why

One observable model for the section; the login state is never cached across showings ([adr/0005](../adr/0005-read-open-at-login-from-the-system-on-every-showing.md)).

## What

`@MainActor @Observable` model: `format`, `dockIconVisible`, `loginItem` state and last message; `refreshLoginItem()`, `setOpenAtLogin(_:)`, `setDockIconVisible(_:)`, `setFormat(_:)`, `openLoginItemsSettings()`, `resetToFirstLaunch()`.

## Definition of Done

- [x] Every double state on every refresh: 0 mismatches
- [x] Refused register/unregister: the state macOS still holds plus a plain message; nothing else changes
- [x] Dock change applies the presentation before returning and is remembered
- [x] Format change is remembered and published
- [x] `make vet && make test` green

## Outcome

- `AppChromeSettingsModel` queries the login service only in `refreshLoginItem()` and
  `setOpenAtLogin(_:)`; building it asks nothing (the test counts 0 queries). The refresh test walks
  every ordered pair of the three states: 0 mismatches.
- A refused change re-reads the state and sets one of two plain messages
  (`registerRefusedMessage` / `unregisterRefusedMessage`); a registration held for approval is not
  a refusal and has no message (AC-02 vs AC-03).
- `onFormatChange` and `onDockIconChange` are the composition's hooks (T12): the menu bar re-draws
  from the first, the settings window is brought back to the front from the second.
- `resetToFirstLaunch()` reloads the cleared preferences and re-applies the agent presentation and
  the default format; open at login is left to the reset's last step (ADR-0003).
- Gate: app bundle 844 tests, 843 passed, 1 skipped (pre-existing), 0 failed.
