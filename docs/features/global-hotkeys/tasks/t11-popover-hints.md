---
id: T11
title: "Name the combinations in the popover controls' help text"
layer: "ui"
deps: ["T9"]
acs: ["AC-06", "AC-15"]
files_hint: ["App/FocusBar/Popover/ControlsView.swift", "App/FocusBar/Popover/FocusPickerView.swift", "App/FocusBarTests/PopoverShortcutHintTests.swift"]
owner: "Andrii R"
estimate: "S"
status: "todo"
---

# T11 — Name the combinations in the popover controls' help text

## Why

Derives from Spec AC-06, AC-15. Spec: [spec.md](../spec.md); design: [sad.md](../sad.md).

## What

Touches: `App/FocusBar/Popover/ControlsView.swift`, `App/FocusBar/Popover/FocusPickerView.swift`, `App/FocusBarTests/PopoverShortcutHintTests.swift`.

## Definition of Done

- [ ] Tests show Start for the stored length, Pause, Resume, Start Next, End Early and Finish carry the label in help text and accessibility hint while the shortcut is on and available, and none otherwise.
- [ ] `make vet && make test` green
