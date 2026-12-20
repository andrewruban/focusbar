---
id: T1
title: "Add GlobalShortcut and the pure ShortcutPressFilter"
layer: "domain"
deps: []
acs: ["AC-05", "AC-15"]
files_hint: ["App/FocusBar/Shortcuts/GlobalShortcut.swift", "App/FocusBar/Shortcuts/ShortcutPressFilter.swift", "App/FocusBarTests/ShortcutPressFilterTests.swift"]
owner: "Andrii R"
estimate: "S"
status: "todo"
---

# T1 — Add GlobalShortcut and the pure ShortcutPressFilter

## Why

Derives from SAD §8 "What counts as a press" and "Physical keys and labels"; ADR-0001. Spec: [spec.md](../spec.md); design: [sad.md](../sad.md).

## What

Touches: `App/FocusBar/Shortcuts/GlobalShortcut.swift`, `App/FocusBar/Shortcuts/ShortcutPressFilter.swift`, `App/FocusBarTests/ShortcutPressFilterTests.swift`.

## Definition of Done

- [ ] Unit tests pin both shortcuts' physical key codes and modifiers, and show the filter turns a held key's repeats into one press and a re-pressed letter with modifiers still down into a new press.
- [ ] `make vet && make test` green
