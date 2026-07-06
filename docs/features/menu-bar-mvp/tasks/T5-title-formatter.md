---
id: T5
title: "TitleFormatter: state -> attributed menu-bar title"
layer: "ui"
deps: ["T2"]
acs: ["AC-02", "AC-05"]
files_hint: ["App/FocusBar/MenuBar/TitleFormatter.swift"]
owner: "Tech Lead"
estimate: "S"
status: "todo"
---

# T5 — TitleFormatter: state → attributed menu-bar title

## Why

Renders the always-visible truth of the timer ([AC-05](../spec.md)) with overtime as a **distinct signed indicator** ([AC-02](../spec.md)). A pure `state → attributed string` function, so it is unit-testable without any AppKit ([sad §5/§8](../sad.md)).

## What

- `App/FocusBar/MenuBar/TitleFormatter.swift` — pure formatter mapping `TimerState` → attributed title:
  - `focus` / `breakRunning` → glyph + fixed `mm:ss`, **unbounded minutes** (e.g. `200:00`), no `h:mm:ss` rollover.
  - `overtime` → glyph + **signed `+mm:ss`** counting up (e.g. `+615:23`) — visibly distinct from a countdown.
  - `idle` / `awaitingNext` → per-state glyph + `"Ready"`, no timer.
  - `paused` → the frozen `mm:ss` (does not tick).
  - Monospaced digits to avoid width jitter ([spec §6.1](../spec.md)).

## Definition of Done

- [ ] Unit test asserts each `TimerState` case's rendered string, including large values (`200:00`, `+615:23`) with no overflow/rollover.
- [ ] Overtime string is unambiguously distinct from a countdown (leading `+`).
- [ ] SwiftFormat + SwiftLint clean.

## Notes

- Pure and AppKit-free — the imperative binding to the `NSStatusItem` title lives in T6.
- Runs in parallel with T3 / T4 / T7 (separate file, only depends on the `TimerState` shape from T2).
