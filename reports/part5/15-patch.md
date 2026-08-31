# Code Patch — Part 5 (chunk 3 of 5: new UI/render-site test suites)

> **Version:** `v0.3.0` — Settings presets · **Range:** `ff2bb85..8b3a98c` (branch `sdd/settings-presets`, merged `6090722`)
> This is **one of five sized code chunks** for `v0.3.0` — the narrative report lives at
> [`../part3/exports/full-report.md`](../part3/exports/full-report.md) (its header indexes all
> five). This chunk: the three wholly new test suites that walk the real hosted `NSView`/`NSWindow`
> tree — the render-site verification the review's recurring "Group B" findings kept finding gaps in.

The patch is **not inlined here**. It lives at [`diffs/code.diff`](diffs/code.diff) (2 021 lines,
~20 A4 pages); this file is the map to it.

## How to (re)generate

```bash
git diff ff2bb85..8b3a98c -- \
  App/FocusBarTests/SettingsViewTests.swift \
  App/FocusBarTests/SettingsWindowControllerTests.swift \
  App/FocusBarTests/PopoverViewTests.swift > reports/part5/diffs/code.diff
```

## What changed, per file

| File | Lines | What it is |
|---|---:|---|
| `App/FocusBarTests/SettingsViewTests.swift` | 1 433 | The single largest test file added this feature — every rendered field, label, button, and inline-error state in the settings window, walked via the real `NSView` tree (`ViewTreeSearch.swift`, part 7), not asserted against view-model state alone. |
| `App/FocusBarTests/SettingsWindowControllerTests.swift` | 433 | Single-instance behaviour (AC-01b), keyboard focus, the commit-on-close race against a timeout (`commitOrTimeout`), and the "second attempt after a shown failure" retry-suppression logic (AC-11, review round 4 F1 / round 5 NEW-1). |
| `App/FocusBarTests/PopoverViewTests.swift` | 137 | The popover-side entry point into the settings window. |
| **Total** | **+2 003 / −0** | |

## Notable hunks

- **`SettingsViewTests.swift`** — read this file's comments, not just its assertions: this is the
  suite the review's "Group B" findings (a recurring class across this whole review history — a
  control that renders but does nothing when clicked) kept catching gaps in. The narrative report's
  §7 covers the pattern.
- **`SettingsWindowControllerTests.swift`** — the `windowBecomesKeyOnShow` test's history is worth
  reading in-file: round 12 claimed removing its default `activateApp` closure body left the gate
  green (false — round 13 found it caught, but only indirectly via suite-ordering); round 14 found
  the underlying mechanism itself genuinely flaky in this headless test host and removed the
  assertion rather than chasing the flake. A specimen of the "does this test still fail if the
  behaviour is removed?" discipline the narrative's §7 describes at length.

## What the diff does *not* show

- **Deleted-then-rewritten work** — see `docs/features/settings-presets/_review/`.
- **The other four chunks of this feature** — see `../part3/exports/full-report.md`'s header.
