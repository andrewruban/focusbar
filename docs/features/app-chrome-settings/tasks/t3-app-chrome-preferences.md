---
id: T3
title: "Add AppChromePreferenceStoring and its preferences-domain adapter"
layer: "infra"
deps: ["T2"]
acs: ["AC-05", "AC-07", "AC-09"]
files_hint: ["App/FocusBar/AppChrome/AppChromePreferences.swift", "App/FocusBarTests/AppChromePreferencesTests.swift"]
owner: "Andrii R"
estimate: "S"
status: "todo"
---

# T3 — Add AppChromePreferenceStoring and its preferences-domain adapter

## Why

Both preferences must be readable before the store opens and in a launch without it ([adr/0001](../adr/0001-keep-presentation-preferences-in-the-preferences-domain.md)).

## What

`AppChromePreferenceStoring` (read and write the Dock choice and the format; `clearFocusBarPreferences()`), the `UserDefaults` adapter, and the one list of FocusBar-defined keys a reset clears — the two new keys and the note-prompt pair.

## Definition of Done

- [ ] Round-trip both values in a throwaway suite, never `UserDefaults.standard`
- [ ] Defaults: Dock off, icon and time
- [ ] A stored value that is not a known format reads as the default
- [ ] `clearFocusBarPreferences()` removes the four listed keys and nothing else in the suite
- [ ] `make vet && make test` green

## Notes

The key list is the source the completeness test in T11 reads.
