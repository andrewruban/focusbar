---
id: T2
title: "Add StateChangeOrigin.shortcut with exhaustive consumers"
layer: "app"
deps: []
acs: ["AC-13"]
files_hint: ["App/FocusBar/Session/SessionController.swift", "App/FocusBar/Session/SessionPersistenceCoordinator.swift", "App/FocusBar/Notifications/NotificationManager.swift", "App/FocusBar/Sound/SoundPlayer.swift", "App/FocusBarTests/ShortcutOriginTests.swift"]
owner: "Andrii R"
estimate: "M"
status: "todo"
---

# T2 — Add StateChangeOrigin.shortcut with exhaustive consumers

## Why

Derives from ADR-0003; spec AC-13. One task because the new case is compile-coupled to every exhaustive switch. Spec: [spec.md](../spec.md); design: [sad.md](../sad.md).

## What

Touches: `App/FocusBar/Session/SessionController.swift`, `App/FocusBar/Session/SessionPersistenceCoordinator.swift`, `App/FocusBar/Notifications/NotificationManager.swift`, `App/FocusBar/Sound/SoundPlayer.swift`, `App/FocusBarTests/ShortcutOriginTests.swift`.

## Definition of Done

- [ ] Tests show a shortcut-origin focus requests no notification permission and plays no sound, a later command-origin focus makes the deferred request, and a shortcut command bumps the coordinator's Engineer generation; no consumer compares origin with ==.
- [ ] `make vet && make test` green
