---
id: T4
title: "NotificationManager: request delivery + permission recheck"
layer: "infra"
deps: []
acs: ["AC-07", "AC-10"]
files_hint: ["App/FocusBar/Notifications/NotificationManager.swift"]
owner: "Andrii R"
estimate: "M"
status: "todo"
---

# T4 — NotificationManager: request delivery + permission recheck

## Why

Derives from [spec AC-07/AC-10](../spec.md), [sad §4 ADR-0003](../sad.md) (app-layer protocol, not
a `FocusCore` port), and [sad §6 Flow 1](../sad.md).

## What

`App/FocusBar/Notifications/NotificationManager.swift`: the protocol + a
`UNUserNotificationCenter`-backed adapter. On a live completion, requests permission lazily (first
use only, per spec §3 Non-goal) and, on every delivery attempt thereafter, checks current
authorization status fresh — never caches a decline as permanent (AC-10). Builds notification
content with actions matching the resulting state (Start Break / Continue Focus / Start Next /
Finish).

## Definition of Done

- [ ] A fake `UNUserNotificationCenter` test double proves: first-use lazy permission request; a
      later declined check produces no delivery and no crash; a later granted check resumes
      delivery with no app-side reset
- [ ] Delivered content's actions match the state table from spec AC-07
- [ ] lint + vet clean

## Notes

Shares this file with T5 (stale/collision handling) — same `files_hint`, serialized lane.
