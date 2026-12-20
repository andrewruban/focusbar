---
id: T1
title: "Add the icon master script, the AppIcon catalog and the App Store plist keys"
layer: "ui"
deps: []
acs: ["AC-12"]
files_hint: ["scripts/release/make-app-icon.swift", "App/FocusBar/Assets.xcassets", "App/FocusBar/Info.plist", "project.yml", "App/FocusBarTests/AppIconTests.swift", "Makefile"]
owner: "Andrii R"
estimate: "M"
status: "done"
---

# T1 — Add the icon master script, the AppIcon catalog and the App Store plist keys

## Why

Derives from SAD §4 (icon, decided inline), §5 (`make-app-icon.swift`, `Assets.xcassets`, `AppIconTests`, `Info.plist`/`project.yml`). Spec: [spec.md](../spec.md) AC-12; design: [sad.md](../sad.md); tests: [test-plan.md](../test-plan.md).

## What

Touches: `scripts/release/make-app-icon.swift`, `App/FocusBar/Assets.xcassets`, `App/FocusBar/Info.plist`, `project.yml`, `App/FocusBarTests/AppIconTests.swift`, `Makefile`.

## Definition of Done

- [ ] `make-app-icon.swift` writes the ten PNGs at their exact pixel sizes and its `--check` mode passes on them and fails, naming the size, on a PNG altered beyond the §4 tolerance; `AppIconTests` show the built app names `AppIcon` and the catalog lists ten correctly sized PNGs; `Info.plist` carries `LSApplicationCategoryType` (productivity) and `ITSAppUsesNonExemptEncryption` false; `make app-icon` regenerates.
- [ ] `make vet && make test` green
