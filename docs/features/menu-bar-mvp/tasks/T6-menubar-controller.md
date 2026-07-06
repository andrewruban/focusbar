---
id: T6
title: "MenuBarController: NSStatusItem + NSPopover host"
layer: "ui"
deps: ["T1", "T5"]
acs: ["AC-05"]
files_hint: ["App/FocusBar/MenuBar/MenuBarController.swift"]
owner: "Tech Lead"
estimate: "M"
status: "todo"
---

# T6 — MenuBarController: NSStatusItem + NSPopover host

## Why

The AppKit plumbing that makes the app visible: an `NSStatusItem` rendering the always-visible attributed title and an `NSPopover` hosting the SwiftUI content ([ADR-0003](../adr/0003-nsstatusitem-popover-menu-bar.md), [sad §5](../sad.md)). Gives precise control over the live title and popover open/close ([AC-05](../spec.md), [spec §6 ≤150 ms](../spec.md)).

## What

- `App/FocusBar/MenuBar/MenuBarController.swift`:
  - Creates the `NSStatusItem`; sets its button's attributed title from `TitleFormatter` (T5), bound to the observed `SessionController` state so the title refreshes on every state change.
  - Left-click on the button toggles an `NSPopover` whose content is a SwiftUI view via `NSHostingController` (the concrete popover content is wired in T9).
  - Owns the popover lifecycle (show/close), targeting the ≤ 150 ms open.

## Definition of Done

- [ ] The status-item title shows the formatter's monospaced attributed string and updates when the observed `state` changes.
- [ ] Clicking the status item toggles a popover hosting a SwiftUI view via `NSHostingController`.
- [ ] Basic VoiceOver label/value on the status-item title ([sad §8](../sad.md)).
- [ ] SwiftFormat + SwiftLint clean.

## Notes

- The `@Observable` controller updates the title **imperatively** through a thin binding ([ADR-0003](../adr/0003-nsstatusitem-popover-menu-bar.md) Neutral consequence).
- Depends on T1 (the app target + `@main`) and T5 (the formatter); the popover's actual content view is bound in T9.
