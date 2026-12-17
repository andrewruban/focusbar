---
id: T11
title: "Add TodayView: summary, session list, statements and copy control"
layer: "ui"
deps: ["T9"]
acs: ["AC-01", "AC-03", "AC-03b", "AC-06", "AC-10", "AC-12", "AC-13"]
files_hint: ["App/FocusBar/Today/TodayView.swift", "App/FocusBarTests/TodayViewTests.swift"]
owner: "Andrii R"
estimate: "M"
status: "todo"
---

# T11 — Add TodayView: summary, session list, statements and copy control

## Why

[spec US-01, US-02, US-05](../spec.md); [sad §5](../sad.md).

## What

A SwiftUI view over `TodayModel`. Reuses `PopoverView`'s existing spacing, the `.borderless` button style already used for "Settings…", and `NoticeBannerView`'s text styling for statements; no new shared component.

## Definition of Done

- [ ] Loaded, empty, empty-and-incomplete, incomplete and failed states each render their own statement
- [ ] Copy control disabled when there is nothing to copy or the read failed; a real click reaches the model
- [ ] Confirmation and failure texts render
- [ ] With more sessions than fit, summary and copy stay in the visible area
- [ ] List text is not selectable
- [ ] `make vet && make test` green

## Notes

Use the hosting technique the existing view tests use; state honestly in the test file what a headless host cannot observe.
