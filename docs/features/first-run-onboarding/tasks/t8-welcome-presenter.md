---
id: T8
title: "Add the welcome activation target and WelcomePresenter"
layer: "app"
deps: ["T1", "T2", "T4", "T5"]
acs: ["AC-02", "AC-03", "AC-05", "AC-06", "AC-07", "AC-08", "AC-10", "AC-13"]
files_hint: ["App/FocusBar/AppChrome/AppPresentation.swift", "App/FocusBar/Onboarding/WelcomePresenter.swift", "App/FocusBarTests/WelcomePresenterTests.swift", "App/FocusBarTests/AppPresentationTests.swift"]
owner: "Andrii R"
estimate: "M"
status: "done"
---

# T8 — Add the welcome activation target and WelcomePresenter

## Why

Derives from SAD §4 (strategy 4), §5 (`WelcomePresenter`, `ActivationFacts`/`ActivationResponse`), §6 (launch flows, coming back, reset, quitting); ADR-0001, ADR-0004. Spec: [spec.md](../spec.md); design: [sad.md](../sad.md); tests: [test-plan.md](../test-plan.md).

## What

Touches: `App/FocusBar/AppChrome/AppPresentation.swift`, `App/FocusBar/Onboarding/WelcomePresenter.swift`, `App/FocusBarTests/WelcomePresenterTests.swift`, `App/FocusBarTests/AppPresentationTests.swift`.

## Definition of Done

- [ ] Unit tests show the activation rule targets the welcome for a reopen and a switch-in while it is open and nothing for the own click; integration tests show the presenter shows the welcome only on a first launch (unreachable store, any record, a restored session, an Engineer preference or the record each prevent it; open at login decides nothing), records it on every ending and never on a quit, opens the settings window when a choice did not take effect, and shows it after a reset.
- [ ] `make vet && make test` green
