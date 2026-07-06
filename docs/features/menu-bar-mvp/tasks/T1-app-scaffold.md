---
id: T1
title: "Scaffold the FocusBar app target + composition root"
layer: "wiring"
deps: []
acs: []
files_hint: ["project.yml", "App/FocusBar/FocusBarApp.swift", "App/FocusBar/Info.plist", "App/FocusBar/System/SystemClock.swift"]
owner: "Tech Lead"
estimate: "M"
status: "todo"
---

# T1 — Scaffold the FocusBar app target + composition root

## Why

The `App/` target and `project.yml` do not yet exist — this feature scaffolds the app layer around the frozen `FocusCore` SDK ([sad §3](../sad.md) brownfield note, [§5](../sad.md)). Standing up the first packaging (XcodeGen + the `.accessory`/`LSUIElement` plist) is the [§11 Medium risk](../sad.md) and the foundation every other task builds on.

## What

- `project.yml` (XcodeGen) declaring the `FocusBar` macOS app scheme (Swift 6, macOS 14.0+), depending on the local `Packages/FocusCore` SPM package. The `.xcodeproj` stays git-ignored (ADR-0004 upstream).
- `App/FocusBar/FocusBarApp.swift` — the `@main` composition root: sets the `.accessory` activation policy (menu-bar-only agent, [sad §3](../sad.md)), constructs the real `SystemClock`. Owns nothing UI yet beyond a bare status item placeholder.
- `App/FocusBar/Info.plist` — `LSUIElement = true` (no Dock icon, no app-switcher entry), App Sandbox on ([sad §2](../sad.md)).
- `App/FocusBar/System/SystemClock.swift` — the `Clock` port adapter over the wall-clock (`now: Instant`), injected into the engine ([sad §5](../sad.md), [engine contract §1.9](../../timer-core/contracts/public-api.md)).

## Definition of Done

- [ ] `xcodegen generate` succeeds and `xcodebuild -scheme FocusBar -destination 'platform=macOS' build` builds clean.
- [ ] The built app launches as a **menu-bar-only agent** — a status item appears, no Dock icon, no main window.
- [ ] `SystemClock().now` returns a wall-clock `Instant` (smoke assertion / trivial test).
- [ ] SwiftFormat + SwiftLint clean.

## Notes

- **Hard rule:** the core imports no AppKit; the app composes concrete adapters at `@main` and injects them ([sad §2/§5](../sad.md)).
- The DMG / code-signing side of the [§7 ship KPI](../sad.md) is exercised later at `/sdd:ship`; this task only needs a locally launchable build and the `project.yml` foundation it builds on.
