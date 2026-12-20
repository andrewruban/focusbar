---
id: T8
title: "Add the start latch to SessionController"
layer: "app"
deps: []
acs: ["AC-12"]
files_hint: ["App/FocusBar/Session/SessionController.swift", "App/FocusBarTests/SessionControllerResetLatchTests.swift"]
owner: "Andrii R"
estimate: "S"
status: "done"
---

# T8 — Add the start latch to SessionController

## Why

No session may start from confirmation to the end of the reset ([adr/0003](../adr/0003-reset-in-a-fixed-order-behind-a-session-start-latch.md)).

## What

A main-actor latch token taken and released by the reset; `start`, `startNext`, `perform(.start)` and `perform(.startNext)` check it. The engine is untouched.

## Definition of Done

- [x] Each starting command refused while held, from idle and from rest
- [x] Non-starting commands unaffected
- [x] Release by token only; a second take is refused
- [x] `make vet && make test` green

## Notes

Re-read the doc comments in `SessionController.perform`.

## Outcome

- `SessionController.takeStartLatch()` / `releaseStartLatch(_:)` / `isStartLatched`, with a
  `StartLatchToken` only the taker holds. `start(focusDuration:title:)` and `startNext()` return
  before `refresh()` while it is held, so a refused start emits no state change and the coordinator
  has nothing to write. `perform(.startNext)` goes through `startNext()`.
- Gate: app bundle 822 tests, 821 passed, 1 skipped (pre-existing), 0 failed.
