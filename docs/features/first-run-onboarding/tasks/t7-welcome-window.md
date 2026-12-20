---
id: T7
title: "Add WelcomeWindowController: fitted window, close as Skip, show and bring to front"
layer: "ui"
deps: ["T6"]
acs: ["AC-01", "AC-03", "AC-08"]
files_hint: ["App/FocusBar/Onboarding/WelcomeWindowController.swift", "App/FocusBarTests/WelcomeWindowControllerTests.swift"]
owner: "Andrii R"
estimate: "S"
status: "todo"
---

# T7 — Add WelcomeWindowController: fitted window, close as Skip, show and bring to front

## Why

Derives from SAD §5 (`WelcomeWindowController`), §8 (activation of an agent app). Mirrors `SettingsWindowController`'s injectable activation. Spec: [spec.md](../spec.md); design: [sad.md](../sad.md); tests: [test-plan.md](../test-plan.md).

## What

Touches: `App/FocusBar/Onboarding/WelcomeWindowController.swift`, `App/FocusBarTests/WelcomeWindowControllerTests.swift`.

## Definition of Done

- [ ] Tests show the window is sized to its content, closing it ends the welcome as Skip exactly once, showing it calls the injected activation once and bringing it forward keeps the model's choices; no test orders a window on screen.
- [ ] `make vet && make test` green
