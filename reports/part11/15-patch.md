# Code Patch — Part 11

> **Version:** `v0.5.0` (untagged) · **Range:** `HEAD^..HEAD` · **Predecessor:** `part10`
> This part's code changes, archived as a raw diff alongside this file.

The patch is **not inlined here** — at 36 lines it would drown the document. It lives at
[`diffs/code.diff`](diffs/code.diff); this file is the map to it.

## How to (re)generate

```bash
./scripts/reports/create-part-report.sh 11
```

The part maps exactly one committed development step. Re-running is rejected once the folder exists.

## What changed, per area

> Auto-filled at scaffold time from `git diff --shortstat`. Fill the last column.
> **Source total: 2 files changed, 14 insertions(+).**

| Area | Files | Lines | What it is |
|---|---:|---:|---|
| `Packages/FocusCore` | 0 | +0 / −0 | untouched |
| `Packages/FocusData` | 0 | +0 / −0 | untouched |
| `App/FocusBar` | 0 | +0 / −0 | untouched |
| `App/FocusBarTests` | 2 | +14 / −0 | `TodayViewTests.clickDrivesTheConfirmation` and `TodayModelCopyTests.onlyCopyWritesToThePasteboard` wait for the sleeper double's parked wait before firing it |
| `project.yml, Makefile` | 0 | +0 / −0 | untouched |

## Notable hunks

1. **`App/FocusBarTests/TodayViewTests.swift`, `clickDrivesTheConfirmation`**: the added
   `#require` and its comment. The comment records the order in `TodayModel.copy()` that makes
   "the confirmation is visible" and "a wait is parked" two different moments, and the CI run in
   which the difference showed.
2. **`App/FocusBarTests/TodayModelCopyTests.swift`, `onlyCopyWritesToThePasteboard`**: the same
   wait before `fireAll()`. This one was found by reading and has never been seen to fail.

## What the diff does *not* show

- **The reproduction.** A temporary 300 ms delay before the model's wait made the old test fail
  with the CI message. It was reverted and is in no commit.
- **The production code the race is about.** `TodayModel.copy()` is unchanged; the report's §5
  quotes the lines.
