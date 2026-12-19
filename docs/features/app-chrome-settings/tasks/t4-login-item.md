---
id: T4
title: "Add LoginItemControlling, LoginItemState and the system adapter"
layer: "infra"
deps: []
acs: ["AC-01", "AC-02", "AC-03", "AC-04"]
files_hint: ["App/FocusBar/AppChrome/LoginItemControlling.swift", "App/FocusBarTests/LoginItemStateTests.swift", "App/FocusBarTests/Support/"]
owner: "Andrii R"
estimate: "S"
status: "todo"
---

# T4 — Add LoginItemControlling, LoginItemState and the system adapter

## Why

macOS holds the truth; the app reads it through a port so tests never touch real login items ([adr/0005](../adr/0005-read-open-at-login-from-the-system-on-every-showing.md)).

## What

`LoginItemState` (`on`, `approvalNeeded`, `off`); `LoginItemControlling` — `state()`, `register()`, `unregister()`, `openLoginItemsSettings()`; the system adapter over the main app's login-item service; a `FakeLoginItem` double in test support.

## Definition of Done

- [ ] Mapping: enabled → on; requires approval → approval needed; not registered and not found → off
- [ ] The double reports any state and can refuse either change
- [ ] The production adapter is never constructed in the test host
- [ ] `make vet && make test` green

## Notes

Look the service's API up with DocumentationSearch before writing the adapter.
