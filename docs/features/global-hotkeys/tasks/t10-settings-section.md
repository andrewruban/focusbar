---
id: T10
title: "Add the shortcuts settings section and the preference key"
layer: "ui"
deps: ["T9"]
acs: ["AC-06", "AC-07", "AC-08", "AC-12"]
files_hint: ["App/FocusBar/Shortcuts/GlobalShortcutsSection.swift", "App/FocusBar/Settings/SettingsView.swift", "App/FocusBar/AppChrome/AppChromePreferences.swift", "App/FocusBarTests/GlobalShortcutsSectionTests.swift"]
owner: "Andrii R"
estimate: "M"
status: "done"
---

# T10 — Add the shortcuts settings section and the preference key

## Why

Derives from ADR-0005; spec AC-06, AC-07, AC-08, AC-12. Spec: [spec.md](../spec.md); design: [sad.md](../sad.md).

## What

Touches: `App/FocusBar/Shortcuts/GlobalShortcutsSection.swift`, `App/FocusBar/Settings/SettingsView.swift`, `App/FocusBar/AppChrome/AppChromePreferences.swift`, `App/FocusBarTests/GlobalShortcutsSectionTests.swift`.

## Definition of Done

- [ ] Model tests show the switch defaults on, saves at once to FocusBarPreferenceKeys.globalShortcutsEnabled (listed in all), lists both shortcuts with labels and availability reasons, and carries the protected-typing text; the reset completeness test covers the key.
- [ ] `make vet && make test` green
