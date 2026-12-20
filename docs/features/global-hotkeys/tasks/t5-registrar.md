---
id: T5
title: "Add the GlobalShortcutRegistering port, its recording double and the system hot-key adapter"
layer: "ports"
deps: ["T1"]
acs: ["AC-07", "AC-08"]
files_hint: ["App/FocusBar/Shortcuts/GlobalShortcutRegistering.swift", "App/FocusBar/Shortcuts/SystemHotKeyRegistrar.swift", "App/FocusBarTests/Support/ShortcutTestDoubles.swift", "App/FocusBarTests/KeyPrivacyTests.swift", "project.yml"]
owner: "Andrii R"
estimate: "M"
status: "done"
---

# T5 — Add the GlobalShortcutRegistering port, its recording double and the system hot-key adapter

## Why

Derives from ADR-0001; SAD §8 "Key privacy" and "Availability". Spec: [spec.md](../spec.md); design: [sad.md](../sad.md).

## What

Touches: `App/FocusBar/Shortcuts/GlobalShortcutRegistering.swift`, `App/FocusBar/Shortcuts/SystemHotKeyRegistrar.swift`, `App/FocusBarTests/Support/ShortcutTestDoubles.swift`, `App/FocusBarTests/KeyPrivacyTests.swift`, `project.yml`.

## Definition of Done

- [ ] The recording double grants, refuses or reports a system-shortcut clash per shortcut and counts held combinations; the system adapter builds and links; a source-level test fails if a key-event global monitor or an event tap appears in App/FocusBar.
- [ ] `make vet && make test` green
