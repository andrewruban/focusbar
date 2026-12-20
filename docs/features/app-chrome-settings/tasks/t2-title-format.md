---
id: T2
title: "Add MenuBarTitleFormat to TitleFormatter and a format-independent accessibility value"
layer: "domain"
deps: []
acs: ["AC-07", "AC-08"]
files_hint: ["App/FocusBar/MenuBar/TitleFormatter.swift", "App/FocusBarTests/TitleFormatterTests.swift"]
owner: "Andrii R"
estimate: "S"
status: "done"
---

# T2 — Add MenuBarTitleFormat to TitleFormatter and a format-independent accessibility value

## Why

The format is a parameter of the existing pure formatter, so the state × format matrix is provable without a view (SAD §5).

## What

`MenuBarTitleFormat` (`iconAndTime` default, `timeOnly`, `iconOnly`); `attributedTitle(for:format:)`; `accessibilityValue(for:)` — phase word (Ready, Focus, Overtime, Break, Paused) and the time — as a function of state alone.

## Definition of Done

- [x] State × format matrix: icon present iff the format shows it; time text present iff the format shows it
- [x] Overtime: a signed time in the two time formats, the overtime symbol in icon only
- [x] Accessibility value identical across the three formats for every state, and naming the phase
- [x] Existing `TitleFormatterTests` pass unchanged for the default format
- [x] `make vet && make test` green

## Notes

Re-read `TitleFormatter`'s doc comments; the `syncTitle` change is T6.

## Outcome

- `MenuBarTitleFormat` lives in `AppChrome/AppChromePreferences.swift`, where SAD §5 places it;
  T3 adds the preference port next to it.
- `TitleFormatter.accessibilityValue(for:)` takes no format, so "identical across formats" holds by
  its signature; the test pins the phase words. `MenuBarController.syncTitle` still announces the
  time alone until T6 switches it.
- If the system cannot supply a glyph, the time is drawn whatever the format, so icon only never
  leaves an empty item.
