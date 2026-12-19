---
id: T6
title: "Draw the menu bar in the chosen format and apply the stored presentation at launch"
layer: "app"
deps: ["T2", "T3", "T5"]
acs: ["AC-06", "AC-06b", "AC-07", "AC-17"]
files_hint: ["App/FocusBar/MenuBar/MenuBarController.swift", "App/FocusBar/FocusBarApp.swift", "App/FocusBarTests/MenuBarControllerTests.swift", "App/FocusBarTests/CompositionTests.swift"]
owner: "Andrii R"
estimate: "M"
status: "todo"
---

# T6 — Draw the menu bar in the chosen format and apply the stored presentation at launch

## Why

The presentation and the first title must be right before the store opens ([adr/0001](../adr/0001-keep-presentation-preferences-in-the-preferences-domain.md), [adr/0006](../adr/0006-switch-the-dock-presentation-at-runtime-and-keep-the-bundle-an-agent.md)).

## What

`MenuBarController` takes the format, re-syncs when it changes and sets the accessibility value from T2; it marks its own click before showing the popover. `AppDelegate.main()` reads the Dock choice; `applicationShouldHandleReopen` and the became-active notification feed the rule; `AppConfiguration.activationPolicy` becomes the default rather than the only value.

## Definition of Done

- [ ] A format change re-draws within one second (injected clock), in every timer state
- [ ] The accessibility value is set from `accessibilityValue(for:)`
- [ ] A click on the item marks itself before the popover shows
- [ ] `AppConfiguration` doc comments re-read and corrected
- [ ] `make vet && make test` green

## Notes

The real Dock and a real login launch are manual checks (spec §6, SAD §11).
