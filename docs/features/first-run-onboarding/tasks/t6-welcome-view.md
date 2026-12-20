---
id: T6
title: "Add WelcomeView: one page, labelled controls, Return and Escape"
layer: "ui"
deps: ["T5"]
acs: ["AC-01", "AC-09", "AC-11"]
files_hint: ["App/FocusBar/Onboarding/WelcomeView.swift", "App/FocusBarTests/WelcomeViewTests.swift"]
owner: "Andrii R"
estimate: "M"
status: "done"
---

# T6 — Add WelcomeView: one page, labelled controls, Return and Escape

## Why

Derives from SAD §5 (`WelcomeView`), §8 (accessibility); spec §6 (fits the smallest display, keyboard and VoiceOver). Reuses the settings window's SwiftUI form conventions (`AppChromeSectionView`, `GlobalShortcutsSectionView` texts). Spec: [spec.md](../spec.md); design: [sad.md](../sad.md); tests: [test-plan.md](../test-plan.md).

## What

Touches: `App/FocusBar/Onboarding/WelcomeView.swift`, `App/FocusBarTests/WelcomeViewTests.swift`.

## Definition of Done

- [ ] View tests show the page names where FocusBar lives and the three ways back, lists the three presets with their lengths, shows the shortcut rows with the settings window's unavailable text and the session line when the model says so, gives every control a label, makes Start the default and Skip the cancel action, and fits 1280 × 800 less the menu bar.
- [ ] `make vet && make test` green
