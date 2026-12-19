---
id: T4
title: "Add LoginItemControlling, LoginItemState and the system adapter"
layer: "infra"
deps: []
acs: ["AC-01", "AC-02", "AC-03", "AC-04"]
files_hint: ["App/FocusBar/AppChrome/LoginItemControlling.swift", "App/FocusBarTests/LoginItemStateTests.swift", "App/FocusBarTests/Support/"]
owner: "Andrii R"
estimate: "S"
status: "done"
---

# T4 — Add LoginItemControlling, LoginItemState and the system adapter

## Why

macOS holds the truth; the app reads it through a port so tests never touch real login items ([adr/0005](../adr/0005-read-open-at-login-from-the-system-on-every-showing.md)).

## What

`LoginItemState` (`on`, `approvalNeeded`, `off`); `LoginItemControlling` — `state()`, `register()`, `unregister()`, `openLoginItemsSettings()`; the system adapter over the main app's login-item service; a `FakeLoginItem` double in test support.

## Definition of Done

- [x] Mapping: enabled → on; requires approval → approval needed; not registered and not found → off
- [x] The double reports any state and can refuse either change
- [x] The production adapter is never constructed in the test host
- [x] `make vet && make test` green

## Notes

Look the service's API up with DocumentationSearch before writing the adapter.

## Outcome

- Looked up with DocumentationSearch (2026-12-19): `SMAppService.mainApp`, `status` (enabled,
  requiresApproval, notRegistered, notFound), `register()` / `unregister()` throwing, and
  `openSystemSettingsLoginItems()`. `register()` throws for an app already registered and for a
  registration the Engineer has not approved; `unregister()` for one it cannot find.
- So the adapter decides a failed change by the state read afterwards
  (`LoginItemState.reflects(registering:)`), not by the error's code: a change already in effect,
  or held for approval, is not reported as refused (AC-03 vs AC-02).
- "Never constructed in the test host" is enforced by an assertion in `SystemLoginItem.init` — a
  construction crashes the host, which `scripts/check-test-run.sh` reports — on top of the launch
  wiring being skipped in the host. The four-way mapping and the in-effect rule are unit-tested;
  a real registration is a manual check (SAD §11).
