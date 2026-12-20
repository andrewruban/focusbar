---
id: T3
title: "Add the permission state and the welcome's request to NotificationManager"
layer: "app"
deps: []
acs: ["AC-04"]
files_hint: ["App/FocusBar/Notifications/NotificationManager.swift", "App/FocusBarTests/NotificationManagerWelcomeTests.swift"]
owner: "Andrii R"
estimate: "S"
status: "done"
---

# T3 — Add the permission state and the welcome's request to NotificationManager

## Why

Derives from SAD §5 (`NotificationManager`), §6 (Allowing notifications from the welcome); ADR-0005. Spec: [spec.md](../spec.md); design: [sad.md](../sad.md); tests: [test-plan.md](../test-plan.md).

## What

Touches: `App/FocusBar/Notifications/NotificationManager.swift`, `App/FocusBarTests/NotificationManagerWelcomeTests.swift`.

## Definition of Done

- [ ] Unit tests with a fake centre show the state maps not asked, allowed (and provisional) and denied; the welcome's request makes exactly one authorization request and spends the launch's one-shot so a later focus start makes none; a second request from the welcome makes none.
- [ ] `make vet && make test` green
