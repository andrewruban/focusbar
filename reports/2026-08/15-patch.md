# Code Patch — 2026-08

> **Version:** `v0.2.0` — Session persistence · **Range:** `v0.1.0..77a1293` (branch `sdd/session-persistence`)
> The full month's code changes, archived as raw diffs alongside this file.

The patch itself is **not inlined here** — at 6 751 lines it would drown the document. It lives as
two generated artifacts in [`diffs/`](diffs/), and this file is the map to them: what changed per
area, and which hunks are worth reading.

## The artifacts

| File | Scope | Size |
|---|---|---|
| [`diffs/code.diff`](diffs/code.diff) | source only — `App/`, `Packages/`, `project.yml`, `Makefile` | 6 751 lines / 359 KB |
| [`diffs/full.diff`](diffs/full.diff) | everything, incl. all SDD artifacts and 22 review records | 31 028 lines / 1.8 MB |

`code.diff` is the one to read. `full.diff` exists because the month's SDD paper trail — the spec
revisions, the ADRs, and especially the 22 review records — *is* part of what happened, and a
source-only diff silently drops it.

## How to (re)generate

```bash
# Source-only (the useful one)
git diff v0.1.0..HEAD -- App Packages project.yml Makefile > reports/2026-08/diffs/code.diff

# Everything
git diff v0.1.0..HEAD > reports/2026-08/diffs/full.diff

# Mailbox-format series (one patch per commit), for archival / re-apply
git format-patch v0.1.0..HEAD -o reports/2026-08/diffs/series/
```

Substitute the next tag for `HEAD` once `v0.2.0` is actually tagged — this range currently ends at
the branch head because the merge has not happened (see the report's §9).

## What changed, per area

| Area | Files | Lines | What it is |
|---|---:|---:|---|
| `Packages/FocusCore` | 3 | +164 | The `SessionStoring` port (+75) and its contract test (+77), plus `previewReconcile` (+12) in `TimerEngine`. **The state machine itself is untouched.** |
| `Packages/FocusData` | 10 | +897 | The entire new package: `SchemaV1`, the two `@Model` types, `SessionStore`, and its 588 LOC of tests. |
| `App/FocusBar` | 9 | +1 289 / −14 | `SessionPersistenceCoordinator` (+823), `AppLifecycleObserver` (+40), `NoticeBannerView` (+39), plus the `SessionController` seam and composition-root wiring. |
| `App/FocusBarTests` | 19 | +3 883 | The restore matrix, crash injection, lifecycle races (+1 264 alone), notice delivery, and the NFR measurements. |
| `project.yml`, `Makefile` | 2 | +73 / −5 | The App Sandbox entitlement wiring (ADR-0001) and the gate fix that made `make test` cover the app bundle. |
| **Total (source)** | **43** | **+6 306 / −19** | |

The shape worth noticing: **3 883 lines of app tests against 1 289 lines of app production code.** That ratio is not incidental — it is what 22 review rounds bought, and §7 of the report explains what it was spent on.

## Notable hunks

Read these first; the rest of the diff is mostly their supporting cast.

- **`Packages/FocusData/Sources/FocusData/SessionStore.swift`** — `recordCompletedFocus` is the
  month's central guarantee: insert the record, upsert the snapshot, **one** `context.save()`.
  Everything AC-06/AC-06b promises rests on that single call being one transaction.
- **`Packages/FocusCore/.../TimerEngine.swift`** — the *only* change to the frozen engine, 12 lines.
  `previewReconcile` runs the real `reconcile` against a struct copy and discards it. Worth reading
  precisely *because* it touches the frozen core; it was added in round 11 to close F127.
- **`App/FocusBar/Session/SessionPersistenceCoordinator.swift`** — the largest single file (+823).
  Its `flushBeforeExit()` and the two drain functions consumed more review rounds than the rest of
  the feature combined. The doc comments record which finding forced each shape; they are the
  highest-value prose in the diff.
- **`App/FocusBar/Session/SessionController.swift`** — small but load-bearing: adds
  `StateChangeOrigin` so the coordinator can tell an Engineer command from a timer tick. One counter
  answering both questions produced six rounds of findings (F112).
- **`App/FocusBarTests/SessionPersistenceCancelExitTests.swift`** — 106 lines, four review rounds
  (19→22). The comments explain why each `drainPendingOperations()` call is that call and not
  `flushBeforeExit()`; it is the clearest worked example of the mutation-validity rule §7 derives.
- **`Makefile`** — the `test-app` target. Before it, the gate ran packages only, and the entire
  persistence wiring was covered by no test at all (F34).

## What the diff does *not* show

- **Deleted-then-rewritten work.** 22 review rounds means much of this code was written more than
  once; the diff shows only the surviving version. The intermediate versions and why they failed are
  in `docs/features/session-persistence/_review/`.
- **`FocusBar.xcodeproj`** — generated from `project.yml` by XcodeGen, not tracked.
