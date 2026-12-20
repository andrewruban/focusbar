---
id: T3
title: "Add AppChromePreferenceStoring and its preferences-domain adapter"
layer: "infra"
deps: ["T2"]
acs: ["AC-05", "AC-07", "AC-09"]
files_hint: ["App/FocusBar/AppChrome/AppChromePreferences.swift", "App/FocusBarTests/AppChromePreferencesTests.swift"]
owner: "Andrii R"
estimate: "S"
status: "done"
---

# T3 — Add AppChromePreferenceStoring and its preferences-domain adapter

## Why

Both preferences must be readable before the store opens and in a launch without it ([adr/0001](../adr/0001-keep-presentation-preferences-in-the-preferences-domain.md)).

## What

`AppChromePreferenceStoring` (read and write the Dock choice and the format; `clearFocusBarPreferences()`), the `UserDefaults` adapter, and the one list of FocusBar-defined keys a reset clears — the two new keys and the note-prompt pair.

## Definition of Done

- [x] Round-trip both values in a throwaway suite, never `UserDefaults.standard`
- [x] Defaults: Dock off, icon and time
- [x] A stored value that is not a known format reads as the default
- [x] `clearFocusBarPreferences()` removes the four listed keys and nothing else in the suite
- [x] `make vet && make test` green

## Notes

The key list is the source the completeness test in T11 reads.

## Outcome

- `FocusBarPreferenceKeys.all` is the one key list. The note-prompt boundary's `UserDefaults`
  extension (`NotePromptModel.swift`) now reads its two keys from it instead of its own literals —
  a one-line change outside `files_hint`, so the reset cannot miss a key that a literal elsewhere
  would hide.
- Keys: `app-chrome.showsDockIcon`, `app-chrome.menuBarTitleFormat`, and the two existing
  `session-flow.notePromptBoundary*` keys (unchanged values, so existing installs keep their
  boundary).
- Gate: app bundle 827 tests, 826 passed, 1 skipped (pre-existing), 0 failed.
