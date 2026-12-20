# Code Patch — Part 15

> **Version:** Month 6 (`v1.0.0`), unreleased · **Range:** `HEAD^..HEAD` · **Predecessor:** `part14`
> This part's code changes, archived as a raw diff alongside this file.

The patch is **not inlined here** — at 5908 lines it would drown the document. It lives at
[`diffs/code.diff`](diffs/code.diff); this file is the map to it.

## How to (re)generate

```bash
./scripts/reports/create-part-report.sh 15
```

The part maps exactly one committed development step. Re-running is rejected once the folder exists.

## What changed, per area

> Auto-filled at scaffold time from `git diff --shortstat`. Fill the last column.
> **Source total: 49 files changed, 4823 insertions(+), 93 deletions(-).**

| Area | Files | Lines | What it is |
|---|---:|---:|---|
| `Packages/FocusCore` | 0 | +0 / −0 | untouched — the public API stays frozen |
| `Packages/FocusData` | 4 | +296 / −0 | the `LocalDataResetting` port and `LocalDataStore` (+105), their tests and the removal benchmark (+191) |
| `App/FocusBar` | 19 | +1728 / −61 | the `AppChrome/` folder (preferences, login item, presentation and activation rule, model, section view, reset and its alerts); the coordinator's reset hold; the session-start latch; the menu-bar formats; the re-seed methods; the composition and `AppDelegate` |
| `App/FocusBarTests` | 26 | +2799 / −32 | new suites for every task, the composition flows, the reset benchmark, test doubles; four existing suites adjusted for the new required wiring |
| `project.yml, Makefile` | 0 | +0 / −0 | no change — the feature is switched on in code (report §5.11) |

## Notable hunks

1. **`Packages/FocusData/Sources/FocusData/LocalDataStore.swift` — `stageDeletion`.** It fetches
   and deletes row by row instead of using the per-type delete, because the per-type delete wrote
   to the file at once. That would have made a failed reset partial (spec AC-13). The finding came
   from `LocalDataStoreTests.failedSaveRemovesNothing`.
2. **`App/FocusBar/AppChrome/LocalDataReset.swift` — `confirm()`.** ADR-0003's order. Nothing
   between the refusal check and taking the latch and hold may `await`.
3. **`App/FocusBar/Session/SessionPersistenceCoordinator.swift` — the "Local-data reset" section.**
   - The hold modes and the held-write continuations.
   - `removeAllLocalData()`'s three drains.
   - `localDataResetGeneration` and `settingsCommitsInFlight`, which came from review findings R1-1
     and R2-3.
   - `awaitLocalDataResetEnd()` and the `.holding` check in `flushBeforeExit()`, from R1-2.
4. **`App/FocusBar/FocusBarApp.swift` — `settingsCommit`, `terminate`, `isLaunchActivation`,
   `refreshLoginItemOnBecomingActive`, `applicationDidFinishLaunching`'s `defer`.** Each one is a
   review finding's fix: R1-1, R1-2, R1-3 and R2-1, R1-4 and R2-4.
5. **`App/FocusBar/Session/SessionController.swift` — the start latch.** The only change beside the
   frozen engine. Its token makes a stale release a no-op.
6. **`App/FocusBar/AppChrome/LocalDataResetPrompt.swift` — `makeConfirmationAlert`,
   `cancelsOnEscape`.** The `NSAlert` key-equivalent finding, and the window-scoped Escape (R1-5,
   R2-2).
7. **`App/FocusBarTests/CompositionPersistenceTests.swift` — the wired-window button count.** The
   new section's borderless button stood in for an existing control on hosts without checkbox
   bridging, so the old count passed for the wrong reason. The count is now measured.

## What the diff does *not* show

- **The review rounds.** Two rounds' fixes are folded into the single commit. The first versions
  are on `sdd/app-chrome-settings`:
  - the inline `onCommit` that applied a discarded commit;
  - the unscoped Escape monitor;
  - the launch stamp taken before the store open.
- **The design artifacts.** `docs/features/app-chrome-settings/` holds the spec, SAD, ADRs, tasks,
  task outcomes and review record. None of them is in the source patch.
- **`FocusBar.xcodeproj`.** It is generated from `project.yml`, which this part does not change.
