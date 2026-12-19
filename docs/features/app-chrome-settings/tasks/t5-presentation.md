---
id: T5
title: "Add PresentationApplying and the reopen / switch-in rule"
layer: "infra"
deps: []
acs: ["AC-05", "AC-06", "AC-06b", "AC-17"]
files_hint: ["App/FocusBar/AppChrome/AppPresentation.swift", "App/FocusBarTests/AppPresentationTests.swift"]
owner: "Andrii R"
estimate: "S"
status: "todo"
---

# T5 — Add PresentationApplying and the reopen / switch-in rule

## Why

The bundle stays an agent and the presentation is switched at runtime ([adr/0006](../adr/0006-switch-the-dock-presentation-at-runtime-and-keep-the-bundle-an-agent.md)).

## What

`PresentationApplying` (apply the agent or regular presentation, without activating); the `NSApplication` adapter; a pure `ActivationResponse` rule deciding, from the event (reopen, became active) and three facts, whether to show the settings window.

## Definition of Done

- [ ] Reopen shows the window in both presentations
- [ ] Became-active shows it only with no visible window, launch finished, and no menu-bar click marked
- [ ] The NSApplication adapter applies the policy before returning (read back in the test host)
- [ ] `make vet && make test` green
