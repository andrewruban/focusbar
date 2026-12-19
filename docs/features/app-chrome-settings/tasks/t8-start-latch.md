---
id: T8
title: "Add the start latch to SessionController"
layer: "app"
deps: []
acs: ["AC-12"]
files_hint: ["App/FocusBar/Session/SessionController.swift", "App/FocusBarTests/SessionControllerResetLatchTests.swift"]
owner: "Andrii R"
estimate: "S"
status: "todo"
---

# T8 — Add the start latch to SessionController

## Why

No session may start from confirmation to the end of the reset ([adr/0003](../adr/0003-reset-in-a-fixed-order-behind-a-session-start-latch.md)).

## What

A main-actor latch token taken and released by the reset; `start`, `startNext`, `perform(.start)` and `perform(.startNext)` check it. The engine is untouched.

## Definition of Done

- [ ] Each starting command refused while held, from idle and from rest
- [ ] Non-starting commands unaffected
- [ ] Release by token only; a second take is refused
- [ ] `make vet && make test` green

## Notes

Re-read the doc comments in `SessionController.perform`.
