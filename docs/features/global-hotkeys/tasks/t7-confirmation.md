---
id: T7
title: "Add the ShortcutConfirmation model and the non-activating panel"
layer: "ui"
deps: []
acs: ["AC-03"]
files_hint: ["App/FocusBar/Shortcuts/ShortcutConfirmation.swift", "App/FocusBar/Shortcuts/ShortcutConfirmationPanel.swift", "App/FocusBarTests/ShortcutConfirmationTests.swift"]
owner: "Andrii R"
estimate: "M"
status: "todo"
---

# T7 — Add the ShortcutConfirmation model and the non-activating panel

## Why

Derives from SAD §8 "Confirmation surface"; spec AC-03, AC-14. Spec: [spec.md](../spec.md); design: [sad.md](../sad.md).

## What

Touches: `App/FocusBar/Shortcuts/ShortcutConfirmation.swift`, `App/FocusBar/Shortcuts/ShortcutConfirmationPanel.swift`, `App/FocusBarTests/ShortcutConfirmationTests.swift`.

## Definition of Done

- [ ] With an injected clock, tests show 2 s and 4 s lifetimes, replacement, dismissal at a request's lapse and an announcement per shown text; the panel is asserted non-activating, never key or main, mouse-transparent and on all Spaces.
- [ ] `make vet && make test` green
