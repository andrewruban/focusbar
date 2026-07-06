---
status: Accepted
owner: "Tech Lead"
reviewers: ["Tech Lead"]
updated_at: "2026-07-06"
feature_size: "S"
ticket: "menu-bar-mvp (Month 1 / v0.1.0)"
---

# 0003 — Build the menu bar with NSStatusItem and an NSPopover-hosted SwiftUI view

- **Status:** Accepted
- **Date:** 2026-07-06
- **Deciders:** Tech Lead (with the user during the design Socratic walk)

## Context

The MVP's whole UI is a menu-bar presence: an always-visible title (a per-state glyph + `mm:ss`, with
overtime as a distinct signed `+mm:ss`) plus a left-click popover of state-valid controls and an
ephemeral focus-duration picker. macOS offers two ways to build this — the AppKit `NSStatusItem` +
`NSPopover` route, or the SwiftUI `MenuBarExtra` scene (macOS 13+). The choice is the app's UI-plumbing
foundation and is hard to reverse once every view hangs off it.

## Decision drivers

- Spec §1 ¶3 / §5: the title must render fixed `mm:ss` with unbounded minutes and a distinct signed `+mm:ss` overtime — precise, jitter-free, monospaced-digit formatting.
- Spec §6 NFR: popover appears within ≤ 150 ms of a status-item click; the app must control open/close.
- `architecture-map.md` module inventory names `MenuBarController` as **AppKit / `NSStatusItem`** — the repo's declared precedent.
- N3: native SwiftUI + AppKit, no web view, no third-party UI kit.

## Considered options

1. **`NSStatusItem` + `NSPopover` + `NSHostingController`** — AppKit status item with an attributed monospaced-digit title; its button toggles an `NSPopover` whose content is a SwiftUI view.
2. **SwiftUI `MenuBarExtra` scene** — declarative `MenuBarExtra { … }.menuBarExtraStyle(.window)`; the label is a SwiftUI `Text`/`Image`.

## Decision outcome

**Chosen:** Option 1 — `NSStatusItem` + `NSPopover` hosting SwiftUI via `NSHostingController`. It gives
full control over the live attributed title (monospaced digits, signed overtime, glyph, no width jitter)
and over popover open/close timing, and matches the architecture-map's named `MenuBarController`. SwiftUI
still owns all popover *content* (native SwiftUI per N3); AppKit is confined to the status-item and
popover plumbing. `MenuBarExtra` was rejected for weaker control over popover behaviour and precise
attributed-title rendering, not because it is unviable.

## Consequences

**Positive**
- Precise, jitter-free title formatting and deterministic popover control.
- Popover content is ordinary SwiftUI — reuses the repo's UI foundation.
- Aligns with the map's `MenuBarController` naming; future menu-bar work extends one shape.

**Negative**
- More AppKit boilerplate than `MenuBarExtra` (status-item setup, popover lifecycle, `NSHostingController`).

**Neutral**
- The status-item title is updated imperatively from the `@Observable` controller (ADR-0001) rather than declaratively; a thin binding bridges the two.

## Links

- Spec: [[../spec.md]] §1, §5, §6
- SAD: [[../sad.md]] §4, §5
- Related ADR: [[0001-observable-session-controller]]
