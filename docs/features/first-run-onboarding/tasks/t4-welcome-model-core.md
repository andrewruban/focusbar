---
id: T4
title: "Add WelcomeModel: opening snapshot, Start and Skip through the settings owners"
layer: "app"
deps: []
acs: ["AC-01", "AC-02", "AC-03", "AC-11", "AC-12"]
files_hint: ["App/FocusBar/Onboarding/WelcomeModel.swift", "App/FocusBarTests/WelcomeModelTests.swift", "App/FocusBarTests/Support/WelcomeTestRig.swift"]
owner: "Andrii R"
estimate: "M"
status: "todo"
---

# T4 — Add WelcomeModel: opening snapshot, Start and Skip through the settings owners

## Why

Derives from SAD §4 (strategy 3), §5 (`WelcomeModel`), §6 (first launch Start, Skip, settings window open); ADR-0003. Spec: [spec.md](../spec.md); design: [sad.md](../sad.md); tests: [test-plan.md](../test-plan.md).

## What

Touches: `App/FocusBar/Onboarding/WelcomeModel.swift`, `App/FocusBarTests/WelcomeModelTests.swift`, `App/FocusBarTests/Support/WelcomeTestRig.swift`.

## Definition of Done

- [ ] Tests over the real settings owners and doubles show the snapshot reads what is in effect, Start applies exactly the changed choices (preset through the settings commit keeping the toggles, Dock, shortcuts) and writes nothing for an unchanged one, Skip writes nothing, a settings-window change made meanwhile is kept unless changed in the welcome, and a changed preset replaces unsaved rhythm edits in the settings form.
- [ ] `make vet && make test` green
