---
id: T12
title: "UI: pending-notice banner in the popover"
layer: "ui"
deps: ["T11"]
acs: ["AC-01", "AC-05", "AC-05b", "AC-10"]
files_hint: ["App/FocusBar/Popover/PopoverView.swift", "App/FocusBar/Popover/NoticeBannerView.swift", "App/FocusBarTests/PopoverControlsTests.swift"]
owner: "Tech Lead"
estimate: "M"
status: "todo"
---

# T12 — UI: pending-notice banner in the popover

## Why

Derives from [ADR-0005](../adr/0005-persist-pending-notices-in-the-session-store.md) and
[CONTEXT.md](../CONTEXT.md)'s "Pending notice" entry: because FocusBar has no window at launch, a
notice is **queued, not timed** — it waits for the next popover open, clears when seen or dismissed,
and survives a further relaunch if never shown. Reuses `PopoverView`/`ControlsView`'s existing SwiftUI
style per `architecture-map.md` §Frontend ("the popover is the reference layout") — no new component
library or design language.

## What

`NoticeBannerView.swift` — a small SwiftUI view rendering one of the four pending-notice kinds
(restore confirmed / could not restore / some records unreadable / this session cannot currently be
saved) with a dismiss action. `PopoverView.swift` reads the coordinator's current pending-notice state
and shows the banner above `FocusPickerView`/`ControlsView` when one is set; dismissing (or the
popover simply having been opened once, per the spec's exact semantics) clears it through the
coordinator, which persists the clear.

## Definition of Done

- [ ] Each of the four notice kinds renders with distinct, correct copy when its flag is set.
- [ ] Opening the popover with a pending notice shows it; dismissing clears it durably (a second
      popover open after dismiss shows nothing).
- [ ] A notice that was never shown survives a simulated relaunch (integration test reusing T7's
      restore path — the flag is still set after restore).
- [ ] No new design system, color palette, or component primitive introduced — verified by using only
      existing SwiftUI modifiers already present in `ControlsView.swift`/`FocusPickerView.swift`.
- [ ] lint + vet clean.

## Notes

Can be built and reviewed in parallel with T13 — both depend only on T11, not on each other.
