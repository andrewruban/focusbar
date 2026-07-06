---
id: T2
title: "SessionController: host the engine, expose state, build AppSettings"
layer: "app"
deps: ["T1"]
acs: ["AC-01"]
files_hint: ["App/FocusBar/Session/SessionController.swift"]
owner: "Tech Lead"
estimate: "M"
status: "todo"
---

# T2 — SessionController: host the engine, expose state, build AppSettings

## Why

The central observation seam of the feature: a single `@Observable @MainActor` owner that mutates the value-type engine and re-publishes `state` ([ADR-0001](../adr/0001-observable-session-controller.md), [sad §4/§5](../sad.md)). Satisfies the engine contract's "host confines all calls to one actor" rule ([contract §4](../../timer-core/contracts/public-api.md)) and the happy-path start ([AC-01](../spec.md)).

## What

- `App/FocusBar/Session/SessionController.swift` — `@Observable @MainActor final class SessionController`:
  - Owns `private var engine: TimerEngine`, constructed with the injected `Clock`; exposes read-only `state`.
  - Command methods wrapping the engine surface ([contract §2](../../timer-core/contracts/public-api.md)): `start`, `pause`, `resume`, `endFocus`, `finishOvertime`, `convertToBreak`, `startNext`, `cancel`, `tick` — each mutates, then re-reads `state`.
  - `start(focusDuration:title:)` builds one `AppSettings` from the **fixed MVP defaults** (overtime on, auto-start off, 5-min short / 15-min long break, long break every 4 focuses — [sad §4](../sad.md)) plus the picked focus duration, and catches `TimerError.nonPositiveFocusDuration`.
- The async tick loop (T3), action set (T4), and title/display concerns (T5) attach to this class in their own tasks.

## Definition of Done

- [ ] Unit test (Swift Testing, injected fake `Clock`): after `start(focusDuration: positive, title:)`, `state == .focus(remaining:)` and the title is carried.
- [ ] `AppSettings` is constructed from the five fixed defaults + the picked duration (asserted in the test).
- [ ] All engine access is on `@MainActor`; no `Date()` in logic.
- [ ] SwiftFormat + SwiftLint clean.

## Notes

- Shares the `SessionController.swift` **lane** with T3 and T4 (overlapping `files_hint`) — `implement` serialises the three; they are still separate reviewable PRs.
- `updateSettings` is **not** exercised in the MVP ([sad §4/§11](../sad.md), upstream finding F5) — do not wire it.
