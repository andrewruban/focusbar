---
id: T8
title: "Add awaitWakeSettled and the history-unavailable fact to the coordinator"
layer: "app"
deps: ["T2"]
acs: ["AC-09", "AC-14"]
files_hint: ["App/FocusBar/Session/SessionPersistenceCoordinator.swift", "App/FocusBarTests/CoordinatorWakeSettledTests.swift"]
owner: "Andrii R"
estimate: "S"
status: "done"
---

# T8 — Add awaitWakeSettled and the history-unavailable fact to the coordinator

## Why

Derives from ADR-0004; spec AC-09, AC-14. Shares the coordinator with T2, so it follows it. Spec: [spec.md](../spec.md); design: [sad.md](../sad.md).

## What

Touches: `App/FocusBar/Session/SessionPersistenceCoordinator.swift`, `App/FocusBarTests/CoordinatorWakeSettledTests.swift`.

## Definition of Done

- [ ] Tests show awaitWakeSettled returns at once with no pending realignment, after it when one is pending, and at once when a reset defers it; the fact is true exactly when markStoreNotDurable ran.
- [ ] `make vet && make test` green
