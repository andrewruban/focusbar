---
id: T8
title: "PopoverView + ControlsView: render only valid controls, wire commands"
layer: "ui"
deps: ["T4", "T7"]
acs: ["AC-01", "AC-04", "AC-07"]
files_hint: ["App/FocusBar/Popover/PopoverView.swift", "App/FocusBar/Popover/ControlsView.swift"]
owner: "Tech Lead"
estimate: "M"
status: "todo"
---

# T8 — PopoverView + ControlsView: render only valid controls, wire commands

## Why

The popover is where the Engineer drives the session ([US-02/US-03](../spec.md)). It must render **only** the state-valid controls ([AC-04](../spec.md)), start a focus ([AC-01](../spec.md)), and traverse the loop — finish/convert overtime, start next ([AC-07](../spec.md)).

## What

- `App/FocusBar/Popover/PopoverView.swift` — root: switches on `SessionController.state`, embeds `FocusPickerView` (T7) when `idle`, and renders `ControlsView` for the running/paused/awaiting states.
- `App/FocusBar/Popover/ControlsView.swift` — renders exactly the buttons in `SessionController.validActions` (T4) and wires each to its command: start / pause / resume / end-early / finish overtime / convert to break / start next / stop.
- The Start button reads the validated `Duration` from `FocusPickerView` and calls `SessionController.start`.

## Definition of Done

- [ ] Component test: for each `TimerState`, only the AC-04 controls are present (an invalid-for-state control is never rendered).
- [ ] Starting from `idle` with a valid duration transitions to a running focus (AC-01) and the controls update.
- [ ] Overtime shows finish + convert; `awaitingNext` shows start-next — the loop is traversable (AC-07).
- [ ] SwiftFormat + SwiftLint clean.

## Notes

- Depends on T4 (the action set) and T7 (the picker); binds to the live controller in T9.
- Renders only — the state-validity truth is derived in T4; this view never re-derives it.
