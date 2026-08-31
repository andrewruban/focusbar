# Code Patch — Part 3

> **Version:** `v0.3.0` — Settings presets · **Range:** `ff2bb85..8b3a98c` (branch `sdd/settings-presets`, merged `6090722`)
> This part's code changes, archived as raw diffs alongside this file.

The patch itself is **not inlined here** — it would drown the document. It lives at
[`diffs/code.diff`](diffs/code.diff), and this file is the map to it: what changed per area, and
which hunks are worth reading.

## How to (re)generate

```bash
./scripts/reports/create-part-report.sh 3 ff2bb85 8b3a98c
```

Re-running never touches this file or the report — only the diff is refreshed. Substitute a tag for
`8b3a98c` once `v0.3.0` is actually tagged.

## What changed, per area

| Area | Files | Lines | What it is |
|---|---:|---:|---|
| `Packages/FocusCore` | 4 | +133 / −3 | The `SettingsStoring` port (16) and its contract test, the `PendingNotice` enum's four new cases + `isDurable`, plus the `SessionStoring` doc-comment correction (review round 17). |
| `Packages/FocusData` | 9 | +543 / −14 | `SchemaV2` (`StoredSettings`, typed columns), `SettingsStore`, the settings write/load latency benchmark, and their tests. |
| `App/FocusBar` | 12 | +2 140 / −60 | `Settings/` (5 new files: `SettingsWindowController`, `SettingsView`, `SettingsController`, `RhythmValidation`, `Presets`) + the `SessionPersistenceCoordinator`/`SessionStoring` extension (T6/T7/T8) + `AppComposition.resolveLaunchStores` (the AC-12 fix). |
| `App/FocusBarTests` | 17 | +5 452 / −19 | The render-site suites (`SettingsViewTests` 1 433 lines, `SettingsWindowControllerTests` 433), restore-matrix, validation tests, and +884/+149 added to two Part-2 suites for the AC-12 behavioral test and the two new NFR benchmarks. |
| `project.yml`, `Makefile` | 1 | +46 / −17 | The `FocusData` package settings additions, and the AC-12 guard script's addition-then-removal across the review rounds (net: removed from `test`/`vet` prerequisites). |
| **Total (source)** | **43** | **+8 314 / −113** | |

The shape worth noticing: **5 452 lines of app tests against 2 140 lines of app production code** (a
~2.5:1 ratio) — the direct cost of 17 review rounds, on top of the shared `SessionPersistenceCoordinator`
this part extends rather than duplicates. §7 of the report explains what the rounds were spent on.

## Notable hunks

Read these first; the rest of the diff is mostly their supporting cast.

- **`App/FocusBar/FocusBarApp.swift` (`resolveLaunchStores`)** — the single most consequential hunk
  of this part: the function that ends the AC-12 guard saga (§7/§5.9). Small (14 lines), but it is
  the reason a 170-line shell script was deleted from the repo.
- **`App/FocusBarTests/CompositionPersistenceTests.swift`** — +884 lines, the largest test delta in
  this part outside `SettingsViewTests.swift`. `launchProductionStoreWiringSharesOnePhysicalContainer`
  is the behavioral AC-12 replacement; read its doc comment for why it cannot be defeated syntactically.
- **`App/FocusBar/Session/SessionPersistenceCoordinator.swift` (extended again)** — `loadSettingsAtLaunch`
  and `commitSettings` are the AC-02/AC-04b/AC-10 core; the per-field fallback in the former and the
  first-failure (not second-failure) notification in the latter are both direct consequences of the
  spec's wording, not defaults chosen for convenience.
- **`App/FocusBar/Settings/RhythmValidation.swift`** — 145 lines that took 8 review rounds (R8-6
  through R11-3) to get the floor/overflow/non-whole-number message ordering exhaustively right.
  Worth reading as a specimen of how many distinct wrong answers one validator can have.
- **`App/FocusBarTests/SettingsViewTests.swift`** — 1 433 lines, the single largest test file in
  this part. Render-site tests that walk the real `NSView` tree, specifically to catch a control
  that renders but does nothing when clicked (the review's recurring "Group B" defect class).
- **`Packages/FocusData/Sources/FocusData/Schema/SchemaV2.swift`** — the store's first-ever schema
  change, kept deliberately small (77 lines, one new `@Model`, zero changes to existing ones) so the
  migration stays `.lightweight`.

## What the diff does *not* show

- **Deleted-then-rewritten work.** 17 review rounds means much of this code was written more than
  once; the diff shows only the surviving version. The intermediate versions and why they failed are
  in `docs/features/settings-presets/_review/`.
- **The retired AC-12 guard script itself** (`scripts/check-single-settings-container.sh`) — the
  diff shows its deletion, not the ~170 lines of shell across four rewrites that led to that
  deletion; those are only in the review history and in `sad.md` §11's own account of the saga.
- **`FocusBar.xcodeproj`** — generated from `project.yml` by XcodeGen, not tracked.
