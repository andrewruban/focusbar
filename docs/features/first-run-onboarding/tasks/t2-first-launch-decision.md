---
id: T2
title: "Add the first-launch facts and rule, the welcome record and the preference presence check"
layer: "domain"
deps: []
acs: ["AC-06", "AC-13"]
files_hint: ["App/FocusBar/Onboarding/FirstLaunchDecision.swift", "App/FocusBar/AppChrome/AppChromePreferences.swift", "App/FocusBarTests/Support/AppChromeTestDoubles.swift", "App/FocusBarTests/AppChromeFlowTests.swift", "App/FocusBarTests/FirstLaunchDecisionTests.swift"]
owner: "Andrii R"
estimate: "M"
status: "done"
---

# T2 — Add the first-launch facts and rule, the welcome record and the preference presence check

## Why

Derives from SAD §4 (strategy 1, 2), §5 (`FirstLaunchFacts`, `FirstLaunchDecision`, `welcomeFinished`, `holdsAnyEngineerPreference`); ADR-0001, ADR-0002. Spec: [spec.md](../spec.md); design: [sad.md](../sad.md); tests: [test-plan.md](../test-plan.md).

## What

Touches: `App/FocusBar/Onboarding/FirstLaunchDecision.swift`, `App/FocusBar/AppChrome/AppChromePreferences.swift`, `App/FocusBarTests/Support/AppChromeTestDoubles.swift`, `App/FocusBarTests/AppChromeFlowTests.swift`, `App/FocusBarTests/FirstLaunchDecisionTests.swift`.

Compile-coupled: `AppChromePreferenceStoring` gains two members, so its three conformers change in the same commit.

## Definition of Done

- [ ] Unit tests show the rule answers yes exactly when the store is reachable and holds no record, the timer restored idle, no Engineer preference is present and no welcome record exists, over the whole fact matrix; the presence check counts each Engineer preference saved at its default and ignores the note-prompt bookkeeping and the record; the record's key is in FocusBarPreferenceKeys.all.
- [ ] `make vet && make test` green
