# App (SwiftUI / Menu Bar) Changes — 2026-07

> Milestone: v0.0.1 — "Timer Core & Project Foundation"

## Summary

**No app / UI code shipped this month — by design.** July delivered the headless engine and the project foundation; the app target (`App/FocusBar/`) does not yet exist. This is the honest state: there is nothing to click yet.

What *did* happen on the app front is **planning**: the menu-bar app is now fully specified and design-ready.

## Spec'd (not yet built) — `menu-bar-mvp`

`docs/features/menu-bar-mvp/spec.md` defines next month's first user-facing surface:

- **Menu-bar title** — glyph + `mm:ss` per engine state, with overtime as a distinct signed `+mm:ss`.
- **State-aware popover** — exposes exactly the engine commands valid in the current state, so the whole `focus → overtime → break → next` loop is drivable by hand.
- **Ephemeral focus-duration picker** — quick-picks + custom minutes; also the input path that surfaces the AC-07 non-positive-duration guard in the UI.
- **Host loop** — drives the engine's `tick()` at a ≤ 1 s cadence while counting, with **0 wakeups** when idle/paused.

5 user stories, 7 acceptance criteria (all 5 coverage types), size **S**. In-memory only.

## New views / screens

None this month. Planned for `v0.1.0`: `MenuBarExtra` status item + popover (`App/FocusBar/MenuBar/`, per the architecture map).

## Controls, forms, states

None this month. The state → title/controls mapping is specified in `menu-bar-mvp/spec.md` §5 (AC-04/AC-05).

## Accessibility

None this month. The spec commits to VoiceOver + keyboard usability (N5) when the UI lands; the title scheme deliberately avoids color-only state encoding for this reason.

## UX decisions locked (for next month)

- Full-loop, state-aware controls (not a minimal 4-button set) so overtime is never a dead-end.
- Menu-bar-only agent app (no Dock icon) for the MVP — an open question pending `sdd:design`.
