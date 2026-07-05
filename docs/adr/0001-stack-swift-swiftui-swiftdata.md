# ADR 0001 — Stack: Swift + SwiftUI/AppKit + system frameworks

- **Status:** Accepted
- **Date:** 2026-07-03
- **Deciders:** FocusBar author (via `survey`)

## Context

FocusBar v1 is a macOS-native, menu-bar-first focus timer for engineers. Requirements demand a native
feel (dark/light, native notifications/shortcuts, no web views — N3), an always-visible menu-bar item,
launch-at-login, App Sandbox / Mac App Store distribution, and local-first storage with reliable writes
(N1, N4). The authored spec `focusbar_v1_plan.md` §8 already names the stack.

## Decision

Build natively in **Swift** (Swift 6 mode) targeting **macOS 14.0+**:

- **SwiftUI** for popover, settings, and onboarding; **AppKit** for `NSStatusItem` (menu bar) and
  `NSPanel` (floating widget) where SwiftUI is insufficient.
- **UserNotifications** for actionable notifications, **ServiceManagement** (`SMAppService`) for
  launch-at-login, **Observation** (`@Observable`) for view models.
- **SwiftData** for persistence (see ADR 0003).

macOS 14 is the floor because SwiftData, Observation, and Swift Testing all require it.

## Consequences

- (+) Native performance, small footprint (N2), first-class notifications/menu-bar/sandbox support.
- (+) No cross-platform runtime; simplest possible privacy labels (no network — N4).
- (−) macOS 14+ only; excludes older systems. Accepted for v1.
- (−) Ties the project to Apple frameworks — irreversible without a rewrite. This is the intended bet.
