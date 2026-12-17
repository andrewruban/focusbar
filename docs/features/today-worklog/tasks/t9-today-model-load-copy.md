---
id: T9
title: "Add Pasteboarding and TodayModel: load states and copy"
layer: "app"
deps: ["T4", "T6", "T7"]
acs: ["AC-03", "AC-03b", "AC-05", "AC-09", "AC-10", "AC-12", "AC-13"]
files_hint: ["App/FocusBar/Today/Pasteboarding.swift", "App/FocusBar/Today/TodayModel.swift", "App/FocusBarTests/TodayModelLoadTests.swift", "App/FocusBarTests/TodayModelCopyTests.swift", "App/FocusBarTests/Support/"]
owner: "Andrii R"
estimate: "M"
status: "done"
---

# T9 — Add Pasteboarding and TodayModel: load states and copy

## Why

[sad §6](../sad.md) seed flows 1 and 2; spec AC-03, AC-09, AC-12.

## What

`Pasteboarding` + `SystemPasteboard`; `@MainActor @Observable TodayModel` with show, hide and copy; a recording pasteboard double.

## Definition of Done

- [ ] Empty day, empty-and-incomplete day and failed read are three distinct states
- [ ] Copy on an empty day, after a failed read, or when the day changed to an empty one writes nothing
- [ ] Accepted write shows a confirmation that clears after two seconds on the injected sleeper; refused write shows the failure
- [ ] Loading and hiding never write to the pasteboard
- [ ] Clock moved past midnight between load and copy: the text carries the new day or nothing is written
- [ ] `make vet && make test` green

## Notes

Holds no store and no `SessionController`. Same file as T10.
