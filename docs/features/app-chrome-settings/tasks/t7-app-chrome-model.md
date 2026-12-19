---
id: T7
title: "Add AppChromeSettingsModel: format, Dock icon and open at login"
layer: "app"
deps: ["T3", "T4", "T5"]
acs: ["AC-01", "AC-02", "AC-03", "AC-04", "AC-05", "AC-07"]
files_hint: ["App/FocusBar/AppChrome/AppChromeSettingsModel.swift", "App/FocusBarTests/AppChromeSettingsModelTests.swift"]
owner: "Andrii R"
estimate: "M"
status: "todo"
---

# T7 — Add AppChromeSettingsModel: format, Dock icon and open at login

## Why

One observable model for the section; the login state is never cached across showings ([adr/0005](../adr/0005-read-open-at-login-from-the-system-on-every-showing.md)).

## What

`@MainActor @Observable` model: `format`, `dockIconVisible`, `loginItem` state and last message; `refreshLoginItem()`, `setOpenAtLogin(_:)`, `setDockIconVisible(_:)`, `setFormat(_:)`, `openLoginItemsSettings()`, `resetToFirstLaunch()`.

## Definition of Done

- [ ] Every double state on every refresh: 0 mismatches
- [ ] Refused register/unregister: the state macOS still holds plus a plain message; nothing else changes
- [ ] Dock change applies the presentation before returning and is remembered
- [ ] Format change is remembered and published
- [ ] `make vet && make test` green
