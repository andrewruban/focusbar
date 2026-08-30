# Code Patch — 2026-08

> **Versions:** `v0.2.0` — Session persistence (`sdd/session-persistence`, merged `ff2bb85`) *and*
> `v0.3.0` — Settings presets (`sdd/settings-presets`, merged `6090722`) · **Range:** `v0.1.0..6090722`
> Both features shipped inside the same calendar month — per `docs/conventions/monthly-reports.md`
> they share this one patch map rather than two. The full month's code changes are archived as one
> raw diff alongside this file.

The patch itself is **not inlined here** — at 15 186 lines it would drown the document. It lives at
[`diffs/code.diff`](diffs/code.diff), and this file is the map to it: what changed per area, and
which hunks are worth reading, for each feature.

## How to (re)generate

```bash
./scripts/reports/create-monthly-report.sh 2026-08 v0.1.0 HEAD
```

Re-running never touches this file or the report — only the diff is refreshed. Substitute the tag
for `HEAD` once a release is actually tagged; the range currently ends at `main`'s head because
neither `v0.2.0` nor `v0.3.0` has been tagged yet (see the report's §9).

## What changed, per area — combined month (`v0.1.0..HEAD`)

| Area | Files | Lines | What it is |
|---|---:|---:|---|
| `Packages/FocusCore` | 5 | +294 | `SessionStoring` (75) + `SettingsStoring` (16) ports, `previewReconcile` (12) in `TimerEngine`, the 8-case `PendingNotice` enum. **The state machine itself is untouched by either feature.** |
| `Packages/FocusData` | 15 | +1 426 | The `FocusData` package in full: `SchemaV1`→`SchemaV2` (the store's first-ever migration), `SessionStore`, `SettingsStore`, and their tests. |
| `App/FocusBar` | 14 | +3 381 / −26 | `SessionPersistenceCoordinator` (extended twice — session write-detection, then the settings counter/notices), `AppLifecycleObserver`, `NoticeBannerView`, `Settings/` (5 new files: window controller, view, controller, validation, presets). |
| `App/FocusBarTests` | 29 | +9 316 | Both features' full test suites: the restore matrix, crash injection, lifecycle races, notice delivery and NFR benchmarks (`session-persistence`); the render-site suites, restore-matrix and AC-12 behavioral test (`settings-presets`). |
| `project.yml`, `Makefile` | 2 | +116 / −5 | The App Sandbox entitlement wiring + `test-app` gate target (`session-persistence`); the `FocusData` package settings additions + the AC-12 guard script's addition-then-removal (`settings-presets`). |
| **Total (source)** | **65** | **+14 533 / −31** | |

**Per feature, measured independently** (not a sum of the rows above — see the report's §10.C for why the arithmetic doesn't net cleanly across three points on one line):

| Feature | Files | Lines | Tests added |
|---|---:|---:|---:|
| `session-persistence` (`v0.1.0..77a1293`) | 43 | +6 306 / −19 | 263 (86 core + 24 data + 153 app) |
| `settings-presets` (`ff2bb85..8b3a98c`) | 43 | +8 314 / −113 | 217 (3 core + 16 data + 198 app) |

The shape worth noticing, feature by feature: `session-persistence` ran **3 883 lines of app tests
against 1 289 lines of `App/FocusBar` production code** (a ~3.0:1 ratio); `settings-presets` ran
**5 452 against 2 140** (a ~2.5:1 ratio, on top of the shared `SessionPersistenceCoordinator` it
extends rather than duplicates). Both ratios are the direct cost of their review counts — 22 rounds
and 17 rounds respectively — and §7 of the report explains what each was spent on.

## Notable hunks — `v0.2.0` session persistence

Read these first among the older feature's changes; the rest of that portion of the diff is mostly
their supporting cast.

- **`Packages/FocusData/Sources/FocusData/SessionStore.swift`** — `recordCompletedFocus` is the
  feature's central guarantee: insert the record, upsert the snapshot, **one** `context.save()`.
  Everything AC-06/AC-06b promises rests on that single call being one transaction.
- **`Packages/FocusCore/.../TimerEngine.swift`** — the *only* change to the frozen engine, 12 lines.
  `previewReconcile` runs the real `reconcile` against a struct copy and discards it. Worth reading
  precisely *because* it touches the frozen core; it was added in round 11 to close F127.
- **`App/FocusBar/Session/SessionPersistenceCoordinator.swift`** — the largest single file (+823 at
  first ship, later extended again by `settings-presets` — see below). Its `flushBeforeExit()` and
  the two drain functions consumed more review rounds than the rest of the feature combined.
- **`App/FocusBar/Session/SessionController.swift`** — small but load-bearing: adds
  `StateChangeOrigin` so the coordinator can tell an Engineer command from a timer tick. One counter
  answering both questions produced six rounds of findings (F112).
- **`App/FocusBarTests/SessionPersistenceCancelExitTests.swift`** — 106 lines, four review rounds
  (19→22). The comments explain why each `drainPendingOperations()` call is that call and not
  `flushBeforeExit()`; it is the clearest worked example of the mutation-validity rule §7 derives.
- **`Makefile`** — the `test-app` target. Before it, the gate ran packages only, and the entire
  persistence wiring was covered by no test at all (F34).

## Notable hunks — `v0.3.0` settings presets

- **`App/FocusBar/FocusBarApp.swift` (`resolveLaunchStores`)** — the single most consequential hunk
  of this feature: the function that ends the AC-12 guard saga (§7.B/§5.23). Small (14 lines), but it
  is the reason a 170-line shell script was deleted from the repo.
- **`App/FocusBarTests/CompositionPersistenceTests.swift`** — +884 lines, the largest test delta in
  either feature outside `SettingsViewTests.swift`. `launchProductionStoreWiringSharesOnePhysicalContainer`
  is the behavioral AC-12 replacement; read its doc comment for why it cannot be defeated syntactically.
- **`App/FocusBar/Session/SessionPersistenceCoordinator.swift` (extended again)** — `loadSettingsAtLaunch`
  and `commitSettings` are the AC-02/AC-04b/AC-10 core; the per-field fallback in the former and the
  first-failure (not second-failure) notification in the latter are both direct consequences of the
  spec's wording, not defaults chosen for convenience.
- **`App/FocusBar/Settings/RhythmValidation.swift`** — 145 lines that took 8 review rounds (R8-6
  through R11-3) to get the floor/overflow/non-whole-number message ordering exhaustively right.
  Worth reading as a specimen of how many distinct wrong answers one validator can have.
- **`App/FocusBarTests/SettingsViewTests.swift`** — 1 433 lines, the single largest test file added
  this month. Render-site tests that walk the real `NSView` tree, specifically to catch a control
  that renders but does nothing when clicked (the review's recurring "Group B" defect class).
- **`Packages/FocusData/Sources/FocusData/Schema/SchemaV2.swift`** — the store's first-ever schema
  change, kept deliberately small (77 lines, one new `@Model`, zero changes to existing ones) so the
  migration stays `.lightweight`.

## What the diff does *not* show

- **Deleted-then-rewritten work.** 22 + 17 review rounds means much of this code was written more
  than once; the diff shows only the surviving version. The intermediate versions and why they
  failed are in `docs/features/session-persistence/_review/` and `docs/features/settings-presets/_review/`.
- **The retired AC-12 guard script itself** (`scripts/check-single-settings-container.sh`) — the
  diff shows its deletion, not the ~170 lines of shell across four rewrites that led to that deletion;
  those are only in the review history and in `sad.md` §11's own account of the saga.
- **`FocusBar.xcodeproj`** — generated from `project.yml` by XcodeGen, not tracked.
