# Code Patch — Part 13

> **Version:** unreleased, after `v0.5.0` · **Range:** `HEAD^..HEAD` · **Predecessor:** `part12`
> This part's code changes, archived as a raw diff alongside this file.

The patch is **not inlined here** — at 417 lines it would drown the document. It lives at
[`diffs/code.diff`](diffs/code.diff); this file is the map to it.

## How to (re)generate

```bash
./scripts/reports/create-part-report.sh 13
```

The part maps exactly one committed development step. Re-running is rejected once the folder exists.

## What changed, per area

> Auto-filled at scaffold time from `git diff --shortstat`. Fill the last column.
> **Source total: 6 files changed, 287 insertions(+), 25 deletions(-).**

| Area | Files | Lines | What it is |
|---|---:|---:|---|
| `Packages/FocusCore` | 0 | +0 / −0 | untouched |
| `Packages/FocusData` | 0 | +0 / −0 | untouched |
| `App/FocusBar` | 2 | +130 / −20 | `SessionPersistenceCoordinator` (enrichment writes counted; the exit flush waits for them), `FocusBarApp` (`AppComposition.makeStoreContainer` bounded by `storeOpenTimeout` through `resultWithin`; the open moved to `openOnDiskContainer`; `ResultSlot`) |
| `App/FocusBarTests` | 3 | +154 / −4 | two new pinning suites, `SessionPersistenceNoteExitTests` and `StoreOpenTimeoutTests`; a reworded comment in `SessionPersistenceCoordinatorTests.forcedUpgradeTimeout`, which said no timeout existed |
| `project.yml, Makefile` | 1 | +3 / −1 | `project.yml`: `MARKETING_VERSION` 0.5.0, with a comment saying when to raise it |

## Notable hunks

1. **`App/FocusBar/Session/SessionPersistenceCoordinator.swift`, `countedEnrichmentWrite` and
   `drainEnrichmentWrites`**: why a count and not a chain — these writes have no order to keep —
   and why the count drops in a `defer`, so a failed write cannot hold the quit.
2. **`SessionPersistenceCoordinator.flushBeforeExit`, its first statement**: the wait sits before
   the `controller` guard and the restore guard, because both return without waiting for anything.
3. **`App/FocusBar/FocusBarApp.swift`, `AppComposition.storeOpenTimeout`**: the doc carries the
   decision — 10 s, not the 2000 ms budget — and that it is the author's, not the owner's.
4. **`AppComposition.resultWithin`**: blocks the main thread on purpose, and its doc says what
   happens to an open it gives up on.
5. **`App/FocusBarTests/SessionPersistenceNoteExitTests.swift`,
   `exitFlushWaitsForAnInFlightNote`**: how the test reads the store at the instant the flush
   returns, and why its one sleep can only err towards passing.

## What the diff does *not* show

- **The fix records and the document corrections** — `session-flow` and `settings-presets`
  `_fixes/2026-12-19-*.md`; `settings-presets` spec §6, `sad.md` §10/§11, `test-plan.md`, task T8 —
  documents, outside the patch's paths.
- **The red runs.** Both pinning tests were run against the unfixed code before the fix; the
  failing lines are quoted in the report's §6, and the unfixed state is in no commit. The store
  test was first run with only its seam (`openOnDisk`, `openTimeout`) in place, so that it failed
  on its assertions rather than to compile.
- **`CHANGELOG.md`'s `[Unreleased]` entry** — outside the patch's paths.
