---
id: T7
title: "SessionPersistenceCoordinator: sole onStateChange owner + observer fan-out"
layer: "app"
deps: []
acs: []
files_hint: ["App/FocusBar/Session/SessionPersistenceCoordinator.swift"]
owner: "Andrii R"
estimate: "M"
status: "todo"
---

# T7 — SessionPersistenceCoordinator: sole onStateChange owner + observer fan-out

## Why

Derives from [sad §4 ADR-0001](../sad.md) — the single highest-priority architectural fix this
feature makes: closes the silent-overwrite hazard on `SessionController.onStateChange`.

## What

Add a `register(_:)` method taking a lightweight observer closure/protocol; `attachTo(controller:)`
keeps its existing persistence logic as-is, then — after the write completes — calls every
registered observer in registration order. No existing call site of `attachTo` changes signature.

## Definition of Done

- [ ] A test proves persistence still writes on every transition after this change
- [ ] A test proves two registered observers both fire, in order, only after the write
- [ ] A test proves registering a second observer does not displace the first (the exact hazard
      this task exists to close)
- [ ] lint + vet clean

## Notes

This task and T8 (its test suite) are the regression net for the coordinator change every later
task (T4/T6 registration in T14) depends on being correct.
