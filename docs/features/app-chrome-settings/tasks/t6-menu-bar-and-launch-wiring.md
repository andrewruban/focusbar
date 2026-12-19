---
id: T6
title: "Draw the menu bar in the chosen format and apply the stored presentation at launch"
layer: "app"
deps: ["T2", "T3", "T5"]
acs: ["AC-06", "AC-06b", "AC-07", "AC-17"]
files_hint: ["App/FocusBar/MenuBar/MenuBarController.swift", "App/FocusBar/FocusBarApp.swift", "App/FocusBarTests/MenuBarControllerTests.swift", "App/FocusBarTests/CompositionTests.swift"]
owner: "Andrii R"
estimate: "M"
status: "done"
---

# T6 — Draw the menu bar in the chosen format and apply the stored presentation at launch

## Why

The presentation and the first title must be right before the store opens ([adr/0001](../adr/0001-keep-presentation-preferences-in-the-preferences-domain.md), [adr/0006](../adr/0006-switch-the-dock-presentation-at-runtime-and-keep-the-bundle-an-agent.md)).

## What

`MenuBarController` takes the format, re-syncs when it changes and sets the accessibility value from T2; it marks its own click before showing the popover. `AppDelegate.main()` reads the Dock choice; `applicationShouldHandleReopen` and the became-active notification feed the rule; `AppConfiguration.activationPolicy` becomes the default rather than the only value.

## Definition of Done

- [x] A format change re-draws within one second (injected clock), in every timer state
- [x] The accessibility value is set from `accessibilityValue(for:)`
- [x] A click on the item marks itself before the popover shows
- [x] `AppConfiguration` doc comments re-read and corrected
- [x] `make vet && make test` green

## Notes

The real Dock and a real login launch are manual checks (spec §6, SAD §11).

## Outcome

- `MenuBarController.titleFormat` re-draws in its `didSet`, so a change shows before the setter
  returns — no clock is needed; the test asserts it in all six `TimerState` cases with no run-loop
  turn. The accessibility value is `TitleFormatter.accessibilityValue(for:)`; the one existing
  assertion that pinned the time-alone value (`MenuBarControllerTests`, intent test) now pins it.
- The click mark: `handleClick` stamps the uptime before the popover or menu takes key;
  `consumeOwnClickMark()` answers once, within `ownClickActivationWindow` (1 s), so a click that
  activated nothing cannot swallow a later switch-in.
- `AppComposition.launchPresentation` and `AppComposition.handleActivation` hold the decisions;
  `AppDelegate.main()`, `applicationShouldHandleReopen` and `applicationDidBecomeActive` only feed
  them. The test host always launches as the agent with today's format, never the developer's own
  stored choice.
- A primary click on a menu bar whose popover has no content hung the test host in
  `NSPopover.show`; every clicking test here gives the popover content first (`clickableMenuBar()`).
- Gate: app bundle 836 tests, 835 passed, 1 skipped (pre-existing), 0 failed. The real Dock icon and
  a launch at login remain manual checks.
