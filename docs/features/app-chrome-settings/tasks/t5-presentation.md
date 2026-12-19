---
id: T5
title: "Add PresentationApplying and the reopen / switch-in rule"
layer: "infra"
deps: []
acs: ["AC-05", "AC-06", "AC-06b", "AC-17"]
files_hint: ["App/FocusBar/AppChrome/AppPresentation.swift", "App/FocusBarTests/AppPresentationTests.swift"]
owner: "Andrii R"
estimate: "S"
status: "done"
---

# T5 — Add PresentationApplying and the reopen / switch-in rule

## Why

The bundle stays an agent and the presentation is switched at runtime ([adr/0006](../adr/0006-switch-the-dock-presentation-at-runtime-and-keep-the-bundle-an-agent.md)).

## What

`PresentationApplying` (apply the agent or regular presentation, without activating); the `NSApplication` adapter; a pure `ActivationResponse` rule deciding, from the event (reopen, became active) and three facts, whether to show the settings window.

## Definition of Done

- [x] Reopen shows the window in both presentations
- [x] Became-active shows it only with no visible window, launch finished, and no menu-bar click marked
- [x] The NSApplication adapter applies the policy before returning (read back in the test host)
- [x] `make vet && make test` green

## Outcome

- `ActivationResponse.showsSettingsWindow(for:_:)` reads one more fact than ADR-0006 lists: the
  presentation. A switch-in is, by the glossary, an activation by the app switcher, which lists
  FocusBar only while the Dock icon is shown; with the agent presentation an activation comes from
  something else (the popover taking key, for instance) and opens nothing. A reopen is unaffected.
  The test walks all 16 combinations of the four facts.
- `ApplicationPresentationTests` switches the test host's own policy and reads it back, restoring
  the agent policy afterwards.
- Carried to T12: with the Dock icon shown, clicking one of FocusBar's notifications also activates
  the app. If that activation reaches the rule unmarked and no window is open, the settings window
  would come forward. T12 wires the activation source and must mark that path, or test that it
  does not reach the rule.
- Review 2026-12-19, finding 3: the rule gained a fourth fact, `isLaunchActivation` — the
  activation that comes with FocusBar's own start (opened from Finder while not running) opens
  nothing (spec AC-06b). `AppComposition.isLaunchActivation` decides it from the launch instant and
  `launchActivationWindow` (2 s, the author's choice under the owner's standing instruction);
  `handleActivation` takes it as a required parameter. Tests: `launchActivationOpensNothing`,
  `launchActivationWindow`, the exhaustive table, and the wired flow. Unverified on a real Finder
  launch.
- Review 2026-12-19 round 2, R2-1: the launch instant is stamped when
  `applicationDidFinishLaunching` returns, after its synchronous store open, not when it is called
  — a slow open (a migration) used up the 2 s first. `AppDelegate` is not reachable from a test;
  this is checked by reading only.
