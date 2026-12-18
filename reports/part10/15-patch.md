# Code Patch — Part 10

> **Version:** `v0.5.0` (untagged) · **Range:** `HEAD^..HEAD` · **Predecessor:** `part9`
> This part's code changes, archived as a raw diff alongside this file.

The patch is **not inlined here** — at 9126 lines it would drown the document. It lives at
[`diffs/code.diff`](diffs/code.diff); this file is the map to it.

## How to (re)generate

```bash
./scripts/reports/create-part-report.sh 10
```

The part maps exactly one committed development step. Re-running is rejected once the folder exists.

## What changed, per area

> Auto-filled at scaffold time from `git diff --shortstat`. Fill the last column.
> **Source total: 54 files changed, 8009 insertions(+), 99 deletions(-).**

| Area | Files | Lines | What it is |
|---|---:|---:|---|
| `Packages/FocusCore` | 0 | +0 / −0 | untouched — the engine and its frozen API are not in this patch |
| `Packages/FocusData` | 11 | +742 / −11 | `SchemaV4` (1 entity, `.lightweight` stage), the `WorklogReading` and `WorklogPreferenceStoring` ports, the `WorklogStore` adapter; schema, migration, day-read, preference and latency tests |
| `App/FocusBar` | 15 | +1400 / −49 | `Today/` (day window, aggregator, formatter, model, view, pasteboard seam), the Timer / Today switch and `PopoverSideModel` in `PopoverView`, the Worklog settings section, the coordinator's day read, completeness judgement and `storeRevision`, composition-root wiring |
| `App/FocusBarTests` | 28 | +5867 / −39 | 17 new test files and 2 new support files (fixtures, test doubles): unit, coordinator-level, hosted-view, flows through the launch wiring, budgets, egress; edits to 9 existing files — new required arguments threaded through, and one corrected checkbox count |
| `project.yml, Makefile` | 0 | +0 / −0 | untouched — new files are picked up by directory |

## Notable hunks

1. **`App/FocusBar/Today/WorklogFormatter.swift`**: read `singleLine`, `escape`, `escapedText` and
   `autolink` together. All four work on Unicode scalars, and each comment names the review finding
   that forced it: per-`Character` escaping let a keycap emoji through (round 1), per-`Character`
   folding left a space inside an address's brackets (round 2).
2. **`App/FocusBar/Session/SessionPersistenceCoordinator.swift`, `readWorklogDay(from:before:)`**:
   ADR-0002 in code. The three reasons a day may be incomplete, and why a read that throws is
   `.failed` and never an empty day.
3. **`SessionPersistenceCoordinator.storeRevision`**: the list of sites that must advance it, and
   the sentence that says what happens when a later write path forgets.
4. **`SessionPersistenceCoordinator.loadOvertimeCountsAsFocus()`**: returns `Bool?`. Its comment
   records that it answered the default on a failed read until review round 1, and what that showed
   the Engineer.
5. **`App/FocusBar/Today/TodayModel.swift`, `reloadAndWaitForBoundary()`**: the wait runs to the
   end of the window that was read, not of the day it is now. The comment explains the
   midnight-spanning read that made the difference visible.
6. **`App/FocusBar/Popover/PopoverView.swift`, `PopoverSideModel`**: why the side is a model and
   not view state, and why "opens on Timer" is a call from the pre-open hook.
7. **`Packages/FocusData/Sources/FocusData/Schema/SchemaV1.swift`,
   `SessionSchemaMigrationPlan`**: the one-line stage that makes the store a v4 store. There is no
   way back from it.
8. **`App/FocusBarTests/CompositionPersistenceTests.swift`,
   `wiredSettingsWindowReadsTheRealEnrichmentStore`**: a small change. Its doc records a count that
   went stale because only the CI host can check it.
9. **`App/FocusBarTests/TodayWorklogEgressTests.swift`**: the source scan behind "nothing leaves
   the app without the copy action", including the test that proves the scanner can find something.

## What the diff does *not* show

- **The versions rewritten in review.** The escaping, the boundary wait, the preference read and
  the picker draft each had an earlier shape that failed a finding. Only the surviving version is
  in the diff; the review record has the history.
- **Feature documents.** The spec, SAD, ADRs, data model, test plan, review record, changelog and
  user guide are not in the patch paths.
- **`FocusBar.xcodeproj`.** It is generated from `project.yml` and not tracked.
- **Anything observed in a running app.** There is nothing to show: the app was not run.
