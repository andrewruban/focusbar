---
id: T9
title: "Wire menu bar + popover into the composition root"
layer: "wiring"
deps: ["T3", "T6", "T8"]
acs: ["AC-01", "AC-07"]
files_hint: ["App/FocusBar/FocusBarApp.swift", "App/FocusBar/MenuBar/MenuBarController.swift"]
owner: "Tech Lead"
estimate: "S"
status: "todo"
---

# T9 — Wire menu bar + popover into the composition root

## Why

Closes the loop: one `SessionController` observed by both the `MenuBarController` title and the popover, so a session driven from the popover is truthfully reflected in the title — and the full `focus → overtime → break → next` loop runs end-to-end ([sad §5/§6 flow 1](../sad.md), [AC-01/AC-07](../spec.md), [spec §7 KPI: full-loop manual demo](../spec.md)).

## What

- `App/FocusBar/FocusBarApp.swift` — construct one `SessionController` (over `SystemClock`) and one `MenuBarController` at `@main`; hold both for the app's lifetime.
- `App/FocusBar/MenuBar/MenuBarController.swift` — set the popover's `NSHostingController` content to `PopoverView` (T8) bound to that same controller.
- Verify by hand: start → count down → overtime → convert → break → awaiting-next → start next, with the title tracking each transition within ≤ 1 s.

## Definition of Done

- [ ] The running app drives the full `focus → overtime → break → next` loop end-to-end from the popover in one sitting.
- [ ] The status-item title and popover always reflect the same single `SessionController` state.
- [ ] `xcodebuild -scheme FocusBar … test` passes.
- [ ] SwiftFormat + SwiftLint clean.

## Notes

- Shares the `MenuBarController.swift` lane with T6; this task binds the concrete popover content T6 left open.
- The manual full-loop demo here is the [§7 "Full-loop manual demo" KPI](../spec.md) gate before the `v0.1.0` tag.
