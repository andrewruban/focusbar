---
id: T13
title: "SettingsView: preset picker, rhythm fields, toggles, and timing notes"
layer: "ui"
deps: ["T9", "T10", "T11", "T12"]
acs: ["AC-01", "AC-03", "AC-04", "AC-05", "AC-06", "AC-07", "AC-09"]
files_hint: ["App/FocusBar/Settings/SettingsView.swift", "App/FocusBarTests/SettingsViewTests.swift"]
owner: "Tech Lead"
estimate: "L"
status: "todo"
---

# T13 — SettingsView: preset picker, rhythm fields, toggles, timing notes

## Why

Derives from [architecture-map.md §Frontend](../../../architecture-map.md) ("a new screen looks like
the settings form... modelled on the closest existing screen, the popover") and
[spec §8 OQ-2](../spec.md): the "applies from the next segment" statement lives as an inline note in
the settings window, shown only while it differs — the popover is unchanged.

## What

`App/FocusBar/Settings/SettingsView.swift` — a SwiftUI form reusing `PopoverView`/`ControlsView`'s
existing style (no new design system, per `architecture-map.md §Frontend`):

- A preset picker (Deep Work / Classic / Sprint) plus a Custom indicator, bound to `SettingsController`
  (T5) + the T4 comparator.
- Four rhythm fields with inline validation errors (T4's messages) for AC-03/AC-04.
- The two behaviour toggles (overtime, auto-start), independent of preset.
- The next-segment / next-boundary timing notes (T9), shown only while the running segment's values
  differ from what's staged.
- The restored-session diff note (T10), shown only while a restored segment's values differ from the
  current stored rhythm, excluding auto-start.

## Definition of Done

- [ ] View test: entering an invalid duration shows the inline message and does not change the staged
      rhythm.
- [ ] View test: entering a threshold below 1 shows the inline message.
- [ ] View test: the active-preset/Custom label updates live as fields change.
- [ ] View test: the next-segment note and the next-boundary note render with visibly distinct text
      and only while their respective condition holds.
- [ ] View test: the restored-session diff note lists only the differing fields, never auto-start.
- [ ] Manual VoiceOver pass once merged (sad.md §11 debt item — accessibility target is unmeasured
      per spec §6 until this pass defines the checklist).
- [ ] lint + vet clean.

## Notes

Depends on T9/T10/T11 for the state it renders and T12 for the window that hosts it — can be built and
unit-tested against mock/stub versions of that state before all four land, then wired together.
