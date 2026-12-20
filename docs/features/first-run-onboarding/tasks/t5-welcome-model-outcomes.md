---
id: T5
title: "Add the login rule, the rhythm outcome, the session line and the notification row to WelcomeModel"
layer: "app"
deps: ["T3", "T4"]
acs: ["AC-04", "AC-05", "AC-07", "AC-09"]
files_hint: ["App/FocusBar/Onboarding/WelcomeModel.swift", "App/FocusBarTests/WelcomeModelOutcomeTests.swift", "App/FocusBarTests/Support/WelcomeTestRig.swift"]
owner: "Andrii R"
estimate: "M"
status: "done"
---

# T5 — Add the login rule, the rhythm outcome, the session line and the notification row to WelcomeModel

## Why

Derives from SAD §6 (Start when a choice does not take effect, A session in progress, Allowing notifications); ADR-0003, ADR-0005; spec §1 (a failed choice opens the settings window). Spec: [spec.md](../spec.md); design: [sad.md](../sad.md); tests: [test-plan.md](../test-plan.md).

## What

Touches: `App/FocusBar/Onboarding/WelcomeModel.swift`, `App/FocusBarTests/WelcomeModelOutcomeTests.swift`, `App/FocusBarTests/Support/WelcomeTestRig.swift`.

## Definition of Done

- [ ] Tests show macOS is asked for open at login only when the switch differs from both the opening and the current state, approval needed or refused and a failed rhythm commit are reported in the Start outcome with the other choices still applied, the session line follows the timer, the notification row offers its button only while macOS has not been asked, and a BENCH line reports Start applied within 1 s.
- [ ] `make vet && make test` green
