# Code Patch — Part 4 (chunk 2 of 5: extensions to existing production files)

> **Version:** `v0.3.0` — Settings presets · **Range:** `ff2bb85..8b3a98c` (branch `sdd/settings-presets`, merged `6090722`)
> This is **one of five sized code chunks** for `v0.3.0` — the narrative report lives at
> [`../part3/exports/full-report.md`](../part3/exports/full-report.md) (its header indexes all
> five). This chunk: every **pre-existing** `App/FocusBar` production file this feature touched —
> the composition root, the session/coordinator seam, and the three small popover-side hooks.

The patch is **not inlined here**. It lives at [`diffs/code.diff`](diffs/code.diff) (1 618 lines,
~16 A4 pages); this file is the map to it.

## How to (re)generate

```bash
git diff ff2bb85..8b3a98c -- \
  App/FocusBar/FocusBarApp.swift \
  App/FocusBar/MenuBar/MenuBarController.swift \
  App/FocusBar/Popover/FocusPickerView.swift \
  App/FocusBar/Popover/NoticeBannerView.swift \
  App/FocusBar/Popover/PopoverView.swift \
  App/FocusBar/Session/SessionController.swift \
  App/FocusBar/Session/SessionPersistenceCoordinator.swift > reports/part4/diffs/code.diff
```

## What changed, per file

| File | Lines | What it is |
|---|---:|---|
| `App/FocusBar/FocusBarApp.swift` | +412 | `AppComposition.resolveLaunchStores` — the AC-12 fix (§7/§5.9 of the narrative report): the one function `applicationDidFinishLaunching` now calls for all store construction, ending the eight-bypass shell-script saga. Plus the settings-window/menu-item composition wiring (T14). |
| `App/FocusBar/Session/SessionController.swift` | +418 | The running-segment freeze group (AC-06) and the auto-start-reads-live exception (AC-07) — the engine-consuming half of the "apply at the next segment" rule. |
| `App/FocusBar/Session/SessionPersistenceCoordinator.swift` | +354 | `consecutiveSettingsWriteFailures`, `loadSettingsAtLaunch()`, `commitSettings()` — the AC-02/AC-04b/AC-10 core, extending the same coordinator Part 2 shipped rather than adding a second one (ADR-0002). |
| `App/FocusBar/Popover/FocusPickerView.swift` | +35 | Pre-start duration override plumbing (AC-08). |
| `App/FocusBar/Popover/PopoverView.swift` | +32 | Wiring for the settings-window entry point from the popover surface. |
| `App/FocusBar/Popover/NoticeBannerView.swift` | +20 | Copy/rendering for the four new settings-scoped notice kinds. |
| `App/FocusBar/MenuBar/MenuBarController.swift` | +10 | The ⌘, key-equivalent hook into the settings window. |
| **Total** | **+1 221 / −60** (1 281 net) | |

## Notable hunks

- **`FocusBarApp.swift`'s `resolveLaunchStores`** — the single most consequential hunk in this
  chunk (and arguably the whole feature): 14 lines that replaced a 170-line shell script. See the
  narrative report's §5.9 and §7 for the full eight-round saga this closed.
- **`SessionPersistenceCoordinator.swift`'s `loadSettingsAtLaunch`/`commitSettings`** — the
  per-field fallback (AC-04b) and first-failure (not second-failure) notification (AC-10) are both
  direct consequences of the spec's wording, not defaults chosen for convenience. See §5.7.
- **`SessionController.swift`** — the frozen-group latch that makes AC-06 true is here, not in the
  engine (`public-api.md` is unmodified) — a spec-level constraint enforced entirely at the
  app/domain boundary.

## What the diff does *not* show

- **Deleted-then-rewritten work** — see `docs/features/settings-presets/_review/` for the rounds
  that rewrote pieces of this file more than once (`SessionPersistenceCoordinator.swift` especially).
- **The other four chunks of this feature** — see `../part3/exports/full-report.md`'s header.
