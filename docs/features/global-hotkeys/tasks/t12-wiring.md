---
id: T12
title: "Wire the shortcuts after the launch restore, release them at quit, re-apply after a reset"
layer: "wiring"
deps: ["T9", "T10", "T11"]
acs: ["AC-09", "AC-11", "AC-12"]
files_hint: ["App/FocusBar/FocusBarApp.swift", "App/FocusBar/AppChrome/LocalDataReset.swift", "App/FocusBarTests/GlobalShortcutCompositionTests.swift"]
owner: "Andrii R"
estimate: "M"
status: "todo"
---

# T12 — Wire the shortcuts after the launch restore, release them at quit, re-apply after a reset

## Why

Derives from ADR-0004, ADR-0005; SAD §6 "Launch, wake and quit", "A reset turns the shortcuts back on". Spec: [spec.md](../spec.md); design: [sad.md](../sad.md).

## What

Touches: `App/FocusBar/FocusBarApp.swift`, `App/FocusBar/AppChrome/LocalDataReset.swift`, `App/FocusBarTests/GlobalShortcutCompositionTests.swift`.

## Definition of Done

- [ ] Composition tests show no combination is claimed before the restore task completes, both are released by the terminate path, a successful reset re-claims them with the switch on and a failed one leaves them, and an unreachable-store launch still claims them.
- [ ] `make vet && make test` green
