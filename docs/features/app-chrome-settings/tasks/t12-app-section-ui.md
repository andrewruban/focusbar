---
id: T12
title: "Add the App section, the reset alerts, and wire them into the settings window"
layer: "ui"
deps: ["T6", "T7", "T11"]
acs: ["AC-01", "AC-02", "AC-03", "AC-05", "AC-07", "AC-09", "AC-10", "AC-11", "AC-13", "AC-14", "AC-16"]
files_hint: ["App/FocusBar/AppChrome/AppChromeSectionView.swift", "App/FocusBar/Settings/SettingsView.swift", "App/FocusBar/FocusBarApp.swift", "App/FocusBarTests/AppChromeSectionTests.swift"]
owner: "Andrii R"
estimate: "M"
status: "todo"
---

# T12 — Add the App section, the reset alerts, and wire them into the settings window

## Why

The section is the only UI of this feature (SAD §4, UI architecture).

## What

`AppChromeSectionView`: open at login with approval-needed text and action, Dock icon, the format picker with each narrower format's description; the separated "Reset local data…" button; the alerts. Composition wires `onWillShow` and the became-active refresh.

## Definition of Done

- [ ] Confirmation alert: cancel is the default button and takes Return; counts shown with zeros
- [ ] Each outcome shows its message
- [ ] Section tested through its model, not by counting AppKit controls
- [ ] Expected control counts in existing settings tests updated through `HostedToggleBridging`
- [ ] `make vet && make test` green

## Notes

- From T5: with the Dock icon shown, a click on one of FocusBar's notifications activates the app.
  Mark that activation as FocusBar's own (as the menu-bar click is), or prove it never reaches
  `ActivationResponse` unmarked — otherwise it opens the settings window.
