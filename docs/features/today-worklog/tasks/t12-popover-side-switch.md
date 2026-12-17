---
id: T12
title: "Add the Timer | Today switch to PopoverView and wire TodayModel"
layer: "ui"
deps: ["T10", "T11"]
acs: ["AC-17", "AC-18"]
files_hint: ["App/FocusBar/Popover/PopoverView.swift", "App/FocusBar/FocusBarApp.swift", "App/FocusBarTests/PopoverSideSwitchTests.swift", "App/FocusBarTests/CompositionTests.swift"]
owner: "Andrii R"
estimate: "M"
status: "todo"
---

# T12 — Add the Timer | Today switch to PopoverView and wire TodayModel

## Why

[spec US-06](../spec.md); [sad §6](../sad.md), "The popover opens and the Engineer switches sides".

## What

`PopoverSide`, a two-segment switch, reset on `PopoverOpenSignal`; show and hide sent to `TodayModel`; `TodayModel` built in the composition root.

## Definition of Done

- [ ] Switch to Today, close, reopen: Timer side
- [ ] Banner and prompt present on both sides; the prompt can be answered from Today; switching dismisses neither
- [ ] Controller state and title text identical before, during and after switching, for a focus and for a break
- [ ] Opening on the Timer side and closing makes zero worklog reads and no extra history read
- [ ] `make vet && make test` green

## Notes

Shares `FocusBarApp.swift` with T7 and T13.
