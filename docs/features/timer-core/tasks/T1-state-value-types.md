---
id: T1
title: "Define observable state value types (TimerState, SegmentKind, Paused)"
layer: "domain"
deps: []
acs: ["AC-02", "AC-05", "AC-06", "AC-08"]
files_hint: ["Packages/FocusCore/Sources/FocusCore/Model/TimerState.swift"]
owner: "Lib owner (FocusCore)"
estimate: "S"
status: "todo"
---

# T1 — Define observable state value types (TimerState, SegmentKind, Paused)

## Why

Derives from [public-api §1.1/§1.2](../contracts/public-api.md) and [sad §5 building blocks](../sad.md); the state set is fixed in [spec §1 ¶3](../spec.md) and [ADR-0002](../adr/0002-overtime-as-distinct-state.md) (overtime is a distinct case, not a negative `remaining`).

## What

Author `Model/TimerState.swift` with the observable state enum and its payload types, exactly per the contract (D2 — timing lives on the state):

- `TimerState`: `idle`, `focus(remaining:)`, `overtime(elapsed:)`, `breakRunning(SegmentKind, remaining:)`, `paused(Paused)`, `awaitingNext(next:)`.
- `SegmentKind`: `focus`, `shortBreak`, `longBreak`.
- `Paused`: `{ segment: SegmentKind, remaining: Duration }`.

All `Sendable + Equatable + Codable`. No engine logic — value types only.

## Definition of Done

- [ ] Types compile in `FocusCore` (no AppKit/SwiftData import).
- [ ] A Codable round-trip `#expect` test passes for every `TimerState` case incl. the `overtime(elapsed:)` and `paused(Paused)` payloads.
- [ ] SwiftFormat + SwiftLint clean.

## Notes

- `overtime` carries `elapsed` (counting **up**), never `remaining` — it has no deadline (ADR-0002).
- Shares no files with T2; the two domain roots run in parallel.
