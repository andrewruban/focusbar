---
id: T13
title: "Chained-focus intent inheritance (display + persisted record)"
layer: "app"
deps: []
acs: ["AC-14", "AC-15"]
files_hint: ["App/FocusBar/Session/SessionController.swift", "App/FocusBar/Session/SessionPersistenceCoordinator.swift", "Packages/FocusCore/Sources/FocusCore/Ports/SessionStoring.swift"]
owner: "Andrii R"
estimate: "M"
status: "todo"
---

# T13 — Chained-focus intent inheritance (display + persisted record)

## Why

Derives from [spec AC-14/AC-15](../spec.md) and [sad §6 Flow F](../sad.md). `startNext()`/auto-start
never pass a title to the frozen `TimerEngine.start(settings:title:)` — the engine's own recorded
title for a chained segment is always `nil` (public-api.md §2.1). Carrying the intent forward for
display is therefore an app-layer-only concern: `SessionController` retains the last manually-typed
intent and keeps showing it across chained segments, without writing it anywhere new.

## What

Add a `displayIntent: String?` (name TBD at implementation) to `SessionController`, set on a manual
`start(focusDuration:title:)` call, left untouched (not reset, not re-derived) across `startNext()`
and auto-start chaining, and only replaced by the next manual start. Never fed into
`recordTaskName` — inheriting must not bump recency (AC-14).

## Definition of Done

- [ ] A test proves a chained focus displays the immediately-preceding manual focus's intent,
      unedited
- [ ] A test proves a mid-chain rhythm edit (settings-presets AC-06) leaves the inherited intent
      unaffected
- [ ] A test proves inheriting does not call `recordTaskName`
- [ ] lint + vet clean
