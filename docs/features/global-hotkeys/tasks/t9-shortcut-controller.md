---
id: T9
title: "Add GlobalShortcutController: queue, interpreter, registrar, draft and status"
layer: "app"
deps: ["T2", "T3", "T4", "T5", "T6", "T7", "T8"]
acs: ["AC-01", "AC-02", "AC-03", "AC-04", "AC-05", "AC-06", "AC-07", "AC-09", "AC-10", "AC-13", "AC-14"]
files_hint: ["App/FocusBar/Shortcuts/GlobalShortcutController.swift", "App/FocusBar/Popover/PopoverView.swift", "App/FocusBarTests/GlobalShortcutControllerTests.swift", "App/FocusBarTests/GlobalShortcutBudgetTests.swift"]
owner: "Andrii R"
estimate: "L"
status: "todo"
---

# T9 — Add GlobalShortcutController: queue, interpreter, registrar, draft and status

## Why

Derives from SAD §5, §6, §8; ADR-0002, ADR-0004. Spec: [spec.md](../spec.md); design: [sad.md](../sad.md).

## What

Touches: `App/FocusBar/Shortcuts/GlobalShortcutController.swift`, `App/FocusBar/Popover/PopoverView.swift`, `App/FocusBarTests/GlobalShortcutControllerTests.swift`, `App/FocusBarTests/GlobalShortcutBudgetTests.swift`.

## Definition of Done

- [ ] With the recording registrar, tests show each press reaches SessionController with origin shortcut, the draft is read and discarded only after a start that left idle, a press waits at most 2 s for a wake realignment, availability is never shown for an unheld combination, on/off claims and releases both, and a BENCH line reports press-to-state p95 ≤ 100 ms and claim ≤ 20 ms.
- [ ] `make vet && make test` green
