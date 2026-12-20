---
id: T4
title: "Add ShortcutPressInterpreter and ShortcutCommand"
layer: "domain"
deps: ["T1"]
acs: ["AC-01", "AC-02", "AC-04", "AC-05", "AC-10", "AC-14"]
files_hint: ["App/FocusBar/Shortcuts/ShortcutPressInterpreter.swift", "App/FocusBarTests/ShortcutPressInterpreterTests.swift"]
owner: "Andrii R"
estimate: "M"
status: "todo"
---

# T4 — Add ShortcutPressInterpreter and ShortcutCommand

## Why

Derives from ADR-0002; spec AC-01, AC-02, AC-04, AC-05, AC-10, AC-14; SAD §10 QG-2. Spec: [spec.md](../spec.md); design: [sad.md](../sad.md).

## What

Touches: `App/FocusBar/Shortcuts/ShortcutPressInterpreter.swift`, `App/FocusBarTests/ShortcutPressInterpreterTests.swift`.

## Definition of Done

- [ ] A table test over every timer state × press sequence shows only popover-offered commands, finish only on a valid second press, every lapse rule, the latch refusal and the history notice flag, with each refusal reason.
- [ ] `make vet && make test` green
