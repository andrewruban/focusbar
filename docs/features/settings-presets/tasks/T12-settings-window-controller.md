---
id: T12
title: "SettingsWindowController: singleton NSWindow hosting SettingsView"
layer: "wiring"
deps: ["T5"]
acs: ["AC-01b"]
files_hint: ["App/FocusBar/Settings/SettingsWindowController.swift", "App/FocusBarTests/SettingsWindowControllerTests.swift"]
owner: "Tech Lead"
estimate: "M"
status: "todo"
---

# T12 — SettingsWindowController: singleton NSWindow hosting SettingsView

## Why

Derives from [ADR-0001](../adr/0001-host-swiftui-content-in-nswindow.md): a plain `NSWindow` whose
content view controller is `NSHostingController<AnyView>`, mirroring how `MenuBarController` hosts
`PopoverView` in the existing `NSPopover` — SwiftUI's `Settings` scene is unavailable since the app
bootstraps through a bare `AppDelegate.main()`.

## What

`App/FocusBar/Settings/SettingsWindowController.swift` — an `NSWindowController` that:

- Lazily creates one `NSWindow` hosting `SettingsView` (T13) via `NSHostingController<AnyView>`.
- On repeat invocation, brings the existing window forward instead of creating a second one.
- Makes the window key and first responder on open (AC-01b: "ready for the Engineer to type into
  it").
- On close, calls `SettingsController`'s commit-on-close path (T5).
- Registers the ⌘, app-menu command that invokes it.

## Definition of Done

- [ ] Test: invoking twice reuses the same window instance (no second window created).
- [ ] Test: opening the window makes it key/first-responder.
- [ ] Test: closing the window triggers exactly one `SettingsController` commit call.
- [ ] Manual click-through once merged (sad.md §11 top risk: window-level keyboard focus +
      activation-policy interaction has no precedent in this app — no Dock icon today).
- [ ] lint + vet clean.

## Notes

`sad.md §11`'s top risk item: this is unverified territory for the app (a window, not a popover, with
no Dock icon). The automated tests above cover what's mechanically testable; the manual VoiceOver +
click-through pass is tracked as a DoD item, not skipped.
