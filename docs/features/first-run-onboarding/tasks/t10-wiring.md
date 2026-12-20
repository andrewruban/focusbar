---
id: T10
title: "Wire the presenter into the launch, the reset and activation routing"
layer: "wiring"
deps: ["T7", "T8", "T9"]
acs: ["AC-01", "AC-06", "AC-08", "AC-10", "AC-13"]
files_hint: ["App/FocusBar/FocusBarApp.swift", "App/FocusBarTests/WelcomeCompositionTests.swift", "App/FocusBarTests/WelcomeBudgetTests.swift", "App/FocusBarTests/Support/CompositionTestWiring.swift"]
owner: "Andrii R"
estimate: "M"
status: "todo"
---

# T10 — Wire the presenter into the launch, the reset and activation routing

## Why

Derives from SAD §5 (`AppComposition` / `AppDelegate`), §10 (welcome shown, work added to a launch); ADR-0004. Spec: [spec.md](../spec.md); design: [sad.md](../sad.md); tests: [test-plan.md](../test-plan.md).

## What

Touches: `App/FocusBar/FocusBarApp.swift`, `App/FocusBarTests/WelcomeCompositionTests.swift`, `App/FocusBarTests/WelcomeBudgetTests.swift`, `App/FocusBarTests/Support/CompositionTestWiring.swift`.

## Definition of Done

- [ ] Composition tests through `completeLaunchWiring` show a fresh store shows the welcome after the restore, a store with data does not, the reset callback reaches the presenter, activations route to the welcome while open and ⌘, still opens settings; BENCH lines report welcome shown ≤ 1 s and the decision ≤ 20 ms p95 on an on-disk store holding data.
- [ ] `make vet && make test` green
