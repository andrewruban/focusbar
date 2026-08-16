---
status: Accepted
owner: "Andrii R"
reviewers: []
updated_at: "2026-08-16"
feature_size: "M"
ticket: "settings-presets"
---

# 0001 — Host SwiftUI content in a plain NSWindow

- **Status:** Accepted
- **Date:** 2026-08-16
- **Deciders:** Andrii R (during the `design` Socratic walk)

## Context

FocusBar's app target has zero window code today — the popover is the app's only UI surface, hosted
via `NSHostingController<AnyView>` inside an `NSPopover`, and the app runs with `.accessory` activation
policy plus `LSUIElement` (no Dock icon, no main window). This feature adds the app's first real
window: a settings surface hosting the four rhythm-duration fields, the long-break threshold, the two
behaviour toggles, and the preset picker (spec AC-01b).

## Decision drivers

- Spec AC-01b: the window must open, take keyboard focus, and close cleanly without ever duplicating.
- The project's UI-reuse discipline: compose the existing design system, don't hand-roll a second
  styling system for one feature.
- The app bootstraps through a bare `AppDelegate.main()`, not a SwiftUI `App`/`Scene` graph — SwiftUI's
  `Settings` scene has no attachment point without a lifecycle rewrite.

## Considered options

1. **SwiftUI content hosted in a plain `NSWindow`** — a new AppKit `SettingsWindowController` owns an
   `NSWindow` whose content view controller is `NSHostingController<AnyView>` wrapping a SwiftUI
   `SettingsView`.
2. **Pure AppKit controls** — `NSTextField`/`NSStepper`/`NSPopUpButton` built directly in an `NSView`,
   no SwiftUI.

(Not considered: SwiftUI's `Settings` scene — excluded by the app's non-SwiftUI-`App` bootstrap; it is
not a legitimate alternative under the current architecture, only a strawman.)

## Decision outcome

**Chosen:** Option 1 — SwiftUI content hosted in a plain `NSWindow`. Reuses the exact hosting pattern
already proven by the popover (`menu-bar-mvp`), so form controls, validation display, and styling stay
in one paradigm across the whole app, instead of hand-building six input controls in a second UI
toolkit.

## Consequences

**Positive**
- One UI paradigm across the popover and the new window.
- Reuses `FocusDurationValidator`'s validation-display pattern instead of reinventing it.
- Less code than parallel AppKit controls duplicating the same six fields.

**Negative**
- `NSHostingController<AnyView>` inside a *window* (not a popover) is new territory for this app —
  window-level keyboard focus and the activation-policy interaction (no Dock icon today) need their
  own verification; the popover never had to take key focus this way.

**Neutral**
- Switching to pure AppKit later is possible but means rewriting the presentation layer for all six
  fields.

## Links

- Spec: [[../spec.md]] (AC-01b, US-01)
- SAD: [[../sad.md]] §4
- Related ADR: [[0002-extend-session-persistence-coordinator-for-settings]]
