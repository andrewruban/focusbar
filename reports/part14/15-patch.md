# Code Patch — Part 14

> **Version:** unreleased, after `v0.5.0` · **Range:** `HEAD^..HEAD` · **Predecessor:** `part13`
> This part's code changes, archived as a raw diff alongside this file.

The patch is **not inlined here** — at 369 lines it would drown the document. It lives at
[`diffs/code.diff`](diffs/code.diff); this file is the map to it.

## How to (re)generate

```bash
./scripts/reports/create-part-report.sh 14
```

The part maps exactly one committed development step. Re-running is rejected once the folder exists.

## What changed, per area

> Auto-filled at scaffold time from `git diff --shortstat`. Fill the last column.
> **Source total: 8 files changed, 211 insertions(+), 21 deletions(-).**

| Area | Files | Lines | What it is |
|---|---:|---:|---|
| `Packages/FocusCore` | 0 | +0 / −0 | untouched |
| `Packages/FocusData` | 3 | +39 / −0 | `SessionEnrichmentStoring.resolvedSessionIDs(among:)` with a one-at-a-time default; `SessionEnrichmentStore`'s one-fetch answer; its test (+14) |
| `App/FocusBar` | 3 | +65 / −21 | `NotePromptModel.refresh` asks once; `SessionPersistenceCoordinator` keeps failed task names and retries them (`unsavedTaskNames`, `recordTaskName`, `retryUnsavedTaskNames`; three call sites); `FocusBarApp` calls the retry from the popover-open hook |
| `App/FocusBarTests` | 2 | +107 / −0 | `NotePromptModelTests`: a counting stand-in and the one-read test; `TaskNameRetryTests`, new |
| `project.yml, Makefile` | 0 | +0 / −0 | untouched |

## Notable hunks

1. **`Packages/FocusData/Sources/FocusData/SessionEnrichmentStoring.swift`, the protocol
   extension**: a default that is correct but slow, there for test stand-ins — and the reason a
   future production conformer must override it.
2. **`App/FocusBar/Popover/NotePromptModel.swift`, `refresh`**: how a failed batched read is
   treated, and why that is the R19-T1 rule rather than a new one.
3. **`App/FocusBar/Session/SessionPersistenceCoordinator.swift`, `failingEnrichmentWriteKinds`'
   doc**: it used to call the stuck banner intended; it now says what retries it.
4. **`App/FocusBar/FocusBarApp.swift`, the popover-open hook**: the retry runs before the notices
   are re-read — the order is what keeps a saved name's banner off screen.

## What the diff does *not* show

- **The before/after measurement** of the popover open came from a throwaway test that was run
  on the fixed and unfixed code and then deleted; the figures are in the report's §6.
- **The red runs.** Quoted in the report's §6; the unfixed state is in no commit.
- **The fix records, the spec §8 and `today-worklog` `sad.md` §11 updates, and the changelog** —
  documents, outside the patch's paths.
