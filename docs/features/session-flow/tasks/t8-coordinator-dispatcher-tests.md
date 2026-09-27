---
id: T8
title: "Coordinator dispatcher tests (ADR-0001 regression net)"
layer: "tests"
deps: ["T7"]
acs: []
files_hint: ["App/FocusBarTests/"]
owner: "Andrii R"
estimate: "S"
status: "todo"
---

# T8 — Coordinator dispatcher tests (ADR-0001 regression net)

## Why

Derives from [sad §11's own risk row](../sad.md) on the coordinator's widened responsibility —
this task is the mitigation named there: "keep the two concerns structurally separate in code."

## What

App-bundle-level test(s) (not just the package-level unit tests in T7) exercising the real
composition-root wiring path once T14 exists — written now against `SessionController` +
`SessionPersistenceCoordinator` directly (mirroring `CompositionSettingsWiringTests`'s precedent of
testing the real production seam, not a hand-built double).

## Definition of Done

- [ ] A test that would fail if a future edit reassigned `onStateChange` a second time instead of
      calling `register(_:)`
- [ ] lint + vet clean
