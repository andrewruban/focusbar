---
id: T7
title: "FocusPickerView: ephemeral duration picker + input guard"
layer: "ui"
deps: ["T2"]
acs: ["AC-03"]
files_hint: ["App/FocusBar/Popover/FocusPickerView.swift"]
owner: "Tech Lead"
estimate: "S"
status: "todo"
---

# T7 — FocusPickerView: ephemeral duration picker + input guard

## Why

Makes the MVP usable at any length and surfaces the engine's non-positive-duration guard as plain UI feedback ([AC-03](../spec.md), [US-04](../spec.md), [sad §6 flow 3](../sad.md)). The chosen length is ephemeral — not persisted (Month 3).

## What

- `App/FocusBar/Popover/FocusPickerView.swift` — SwiftUI (native, N3):
  - Quick-pick buttons + a custom-minutes text field.
  - Validation before commanding the engine: block empty / zero / negative / non-numeric input, showing **"a positive focus length is required"** and issuing no start; accept **positive fractional** minutes (e.g. `0.1` = 6 s).
  - On a valid value, hand the chosen `Duration` to `SessionController.start` (the button lives in T8's controls; this view exposes the validated value + inline error).

## Definition of Done

- [ ] Component test: a valid positive value (incl. `0.1`) yields a start-eligible `Duration`.
- [ ] Component test: each of empty / `0` / negative / non-numeric is blocked, shows the AC-03 message, and issues no start.
- [ ] Dynamic Type + light/dark render correctly ([sad §8](../sad.md)).
- [ ] SwiftFormat + SwiftLint clean.

## Notes

- Defence in depth: the engine also throws `TimerError.nonPositiveFocusDuration` ([contract §2.1](../../timer-core/contracts/public-api.md)) — this view is the first, friendlier gate ([sad §6 flow 3](../sad.md)).
- Reuses existing SwiftUI primitives / system materials ([architecture-map §Frontend](../../../architecture-map.md)) — no new design-system component.
