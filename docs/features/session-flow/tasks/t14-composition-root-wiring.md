---
id: T14
title: "Composition root: wire SchemaV3, register notifier + sound observers"
layer: "wiring"
deps: ["T1", "T2", "T4", "T6", "T7"]
acs: []
files_hint: ["App/FocusBar/FocusBarApp.swift"]
owner: "Andrii R"
estimate: "M"
status: "todo"
---

# T14 — Composition root: wire SchemaV3, register notifier + sound observers

## Why

Derives from [sad §5's decomposition + ADR-0001](../sad.md) — the one place every piece of this
feature actually gets assembled into a running app.

## What

In `AppComposition`/`wirePersistence()`: resolve the store container at `SchemaV3` (was
`SchemaV2`); construct `SessionEnrichmentStore` from the same container; construct
`NotificationManager` and `SoundPlayer`; register both via `SessionPersistenceCoordinator.register(_:)`
(T7) before the first tick can fire.

## Definition of Done

- [ ] `make run` launches a signed build that resolves a `SchemaV3` store
- [ ] Both observers are confirmed registered (via T8's test) before any session event
- [ ] lint + vet clean
