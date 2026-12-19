# Code Patch — Part 12

> **Version:** `v0.5.0` · **Range:** `HEAD^..HEAD` · **Predecessor:** `part11`
> This part's code changes, archived as a raw diff alongside this file.

The patch is **not inlined here** — at 1112 lines it would drown the document. It lives at
[`diffs/code.diff`](diffs/code.diff); this file is the map to it.

## How to (re)generate

```bash
./scripts/reports/create-part-report.sh 12
```

The part maps exactly one committed development step. Re-running is rejected once the folder exists.

## What changed, per area

> Auto-filled at scaffold time from `git diff --shortstat`. Fill the last column.
> **Source total: 13 files changed, 775 insertions(+), 33 deletions(-).**

| Area | Files | Lines | What it is |
|---|---:|---:|---|
| `Packages/FocusCore` | 0 | +0 / −0 | untouched |
| `Packages/FocusData` | 0 | +0 / −0 | untouched |
| `App/FocusBar` | 5 | +235 / −14 | `TodayView` (list height), `MenuBarController` (quit action, right-click menu, sizing before show, outside-click watch), `PopoverView` (footer quit control), `SettingsWindowController` (window content size), `FocusBarApp` (⌘Q menu item, wiring) |
| `App/FocusBarTests` | 7 | +537 / −18 | the pinning tests of all five fixes; tests that pick the popover's controls by position updated for the footer's second control |
| `project.yml, Makefile` | 1 | +3 / −1 | `Makefile`: the comment on how to quit a running build |

## Notable hunks

1. **`App/FocusBar/MenuBar/MenuBarController.swift`, `togglePopover` and
   `sizePopoverToContent`**: the popover is sized to its content after the pre-open hook and before
   `show`, then the outside-click watch starts. The order is the fix for two of the five defects.
2. **`MenuBarController.watchOutsideClicks`**: the system-wide monitor, a settable closure so a
   test can stand in for it. Its doc records why `.transient` alone does not close the popover for
   an app that is never active.
3. **`MenuBarController.presentContextMenu` and `configureButton`**: the menu is popped up, never
   assigned to `statusItem.menu`, and the button sends its action for a right mouse-up too.
4. **`App/FocusBar/Settings/SettingsWindowController.swift`, `sized`**: why the size is set at the
   window and not inside `SettingsView` — three render-site tests compare that view's width.
5. **`App/FocusBar/Today/TodayView.swift`, `sessionList`**: one modifier, with the reason it is
   needed in a popover and not in a test window.
6. **`App/FocusBarTests/CompositionPersistenceTests.swift`,
   `popoverSettingsAffordanceOpensTheRealWindow`**: it compared heights against a popover with no
   settings action; with the footer present either way that stopped distinguishing anything, and
   it now counts the hosted controls.

## What the diff does *not* show

- **The out-of-app measurements.** The before/after numbers in the report's §6 come from
  throwaway AppKit programs run on the development machine; they are in no commit.
- **A first attempt at the settings window's size**, inside `SettingsView`, which the gate
  refused. Only the surviving version is in the diff.
- **The fix records and the spec change** (`menu-bar-mvp` AC-08) — documents, outside the
  patch's paths.
