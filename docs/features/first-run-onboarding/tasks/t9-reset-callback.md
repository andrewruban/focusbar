---
id: T9
title: "Call back once a successful reset's outcome message is dismissed"
layer: "app"
deps: []
acs: ["AC-10"]
files_hint: ["App/FocusBar/AppChrome/LocalDataResetPrompt.swift", "App/FocusBarTests/LocalDataResetPromptCallbackTests.swift"]
owner: "Andrii R"
estimate: "S"
status: "done"
---

# T9 — Call back once a successful reset's outcome message is dismissed

## Why

Derives from SAD §5 (`LocalDataResetPrompt`), §6 (A reset brings the welcome back). Spec: [spec.md](../spec.md); design: [sad.md](../sad.md); tests: [test-plan.md](../test-plan.md).

## What

Touches: `App/FocusBar/AppChrome/LocalDataResetPrompt.swift`, `App/FocusBarTests/LocalDataResetPromptCallbackTests.swift`.

## Definition of Done

- [ ] Tests with recording alerts show the callback runs once, after the done message returns, for a reset that is done or done with open at login still on, and never for one that failed, was refused or was cancelled.
- [ ] `make vet && make test` green
