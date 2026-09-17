---
id: T9
title: "FocusPickerView: recent-task autocomplete"
layer: "ui"
deps: ["T2"]
acs: ["AC-01", "AC-02", "AC-03", "AC-04"]
files_hint: ["App/FocusBar/Popover/FocusPickerView.swift"]
owner: "Andrii R"
estimate: "M"
status: "todo"
---

# T9 — FocusPickerView: recent-task autocomplete

## Why

Derives from [spec AC-01/AC-02/AC-03/AC-04](../spec.md) and [sad §6 Flow D, Flow E](../sad.md).
`FocusPickerView`'s "Task (optional)" field and its 200-char cap already exist (`FocusPickerModel`)
— this task only adds the autocomplete layer.

## What

Extend `FocusPickerModel`/`FocusPickerView` to query `SessionEnrichmentStoring.recentTaskNames()`
on each keystroke (≥1 character), show up to 5 case-insensitive prefix matches most-recent-first,
and fill the field exactly on selection. An empty/untouched field shows nothing (shared-screen
privacy, per the clarify pass).

## Definition of Done

- [ ] A test proves an empty field offers zero suggestions
- [ ] A test proves prefix matching, ≤5 results, most-recent-first ordering
- [ ] Existing AC-01/AC-02 behavior (200-char cap, optional start) is unregressed
- [ ] lint + vet clean
