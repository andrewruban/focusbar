---
id: T5
title: "NotificationManager: stale-action no-op + auto-start-chained informational branch"
layer: "app"
deps: ["T4"]
acs: ["AC-07b", "AC-09"]
files_hint: ["App/FocusBar/Notifications/NotificationManager.swift"]
owner: "Andrii R"
estimate: "M"
status: "todo"
---

# T5 — NotificationManager: stale-action no-op + auto-start-chained informational branch

## Why

Derives from [spec AC-07b/AC-09](../spec.md) and [sad §6 Flow 2, Flow J](../sad.md) — the two edge
branches a devil's-advocate pass surfaced during `specify`.

## What

Extend `NotificationManager` (T4) with: (1) a session-id check on the delegate callback — a tapped
action whose originating session id no longer matches the current session is a silent no-op,
dismissing only the notification; (2) at delivery-request time, if auto-start has already advanced
to the next segment, build the notification with no action buttons (informational only).

## Definition of Done

- [ ] A test proves a stale-session tap produces no command and no crash
- [ ] A test proves an already-auto-chained completion's notification carries zero actions
- [ ] lint + vet clean

## Notes

Same file as T4 — this task rides T4's lane (`implement` may gate/commit them together).
