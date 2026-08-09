---
status: Draft
owner: "Tech Lead"
updated_at: "2026-08-08"
feature_size: "M"
---

# Review (round 15) — session-persistence — 2026-08-08

**Verdict: CHANGES REQUESTED**

| | |
|---|---|
| Scope | `git diff 4a6cda9..HEAD` — the round-14 fix delta (`2d9f85b` F148–F152, `b76af5c` F153, `81b0a88` tracker), read against the whole feature diff `git diff 6d5870ec4de7e29cf339e25576fe0a22c4727d15..HEAD` |
| Reviewers | Both clean-context `sdd:reviewer` dispatches (opus, effort high) failed before producing a report — the account hit its monthly spend limit mid-run. Per user instruction ("proceed"), the review was completed directly in-session instead of re-dispatching: every claim below was verified by reading the cited source lines myself, not paraphrased from a subagent. |
| Gate | `make vet` clean (exit 0, both SwiftPM packages). `make test` exit 0 — FocusCore + FocusData SwiftPM suites (24 tests, 4 suites) and the `xcodebuild` app-bundle suite all green. |
| Dispatcher cross-checks | Independently traced `restore()`'s new guard (`:359`) against `performWakeRealignment`'s own pre-existing guard (`:560`) to determine which one actually makes a racing wake inert during `restore()`'s read; confirmed only one production call site exists for `restore()` (`FocusBarApp.swift:85`); enumerated every stored property in both `SessionPersistenceCoordinator` and `SessionController` against F151's reworded `@ObservationIgnored` rule; confirmed `attach`'s closure (`:311`) assigns `pendingWrite` directly, independent of `chainedThrowing`, matching F152's replacement text; traced the new regression test's assertions against `DelayedSessionStoring`'s actual read/write semantics to determine which assertion(s) genuinely discriminate a guard removal. |

## Round-14 closure verdicts

| # | Verdict | Note |
|---|---|---|
| F148 | **CLOSED** | `restore()` now has `guard !hasCompletedRestore else { return }` (`:359`), placed after the existing `guard let controller` and before the `defer` that flips the flag. The only production call site (`FocusBarApp.swift:85`) calls it once, so the guard closes the documented-but-unenforced precondition. The new test `restoreCalledTwiceDoesNotReopenTheIdleClobberWindow` genuinely discriminates a guard removal via its write-count assertion (`:456-457`) — verified by tracing `DelayedSessionStoring.loadLiveSnapshot()`: `stubbedSnapshot` is never mutated by writes, so a second (un-guarded) `restore()` call would re-read the same stale row, re-reconcile, and issue an additional write the guarded version does not. |
| F149 | **CLOSED**, replacement introduces F154 | The unqualified claim at the old `:374-377` is gone; the surviving text (`:372-380`) states the invariant once. But the replacement's stated *reason* is wrong — see F154. |
| F150 | **CLOSED** | The idle-ness non sequitur and the "exactly what it should do" mischaracterization of the fall-through are both gone from `:410-416`; the current text states only the true reason (F148's guard makes the branch structurally unreachable) and points forward rather than re-arguing correctness of an unreachable path. |
| F151 | **CLOSED** | Enumerated every stored property in both `SessionPersistenceCoordinator` (13 properties) and `SessionController` (5 properties) against the reworded rule at `:32-39` ("every **mutable** stored property is `@ObservationIgnored` unless a view reads it directly; `let` properties need no annotation"). Holds without exception: `store` and `tickInterval` are `let` and correctly unannotated; `pendingNotice` and `SessionController.state` are the two view-read `var`s and correctly unannotated; every other stored `var` in both types carries `@ObservationIgnored`. |
| F152 | **CLOSED** | The reworded doc at `:208-215` ("`pendingWrite` is nil ... unless the Engineer acts during it — `attach`'s closure chains a write of its own the moment a command fires, independent of `chainedThrowing`") matches the code exactly: `attach`'s closure (`:311`) assigns `self.pendingWrite = Task { ... }` directly, never through the `chainedThrowing` helper used elsewhere (e.g. `:465`). |
| F153 | **CLOSED** | `docs/features/timer-core/contracts/api-sync-report.md:7` `last_reconcile` restored to `"2026-07-05 — data-model.md gained Snapshot.capturedAt; F1 closed"`, its true prior value. |

## AC coverage

The round-14 delta touches only `SessionController.swift`, `SessionPersistenceCoordinator.swift` (comments plus the new guard), one test file, `tracker.md`, and `api-sync-report.md` — no change to `spec.md`, `sad.md`, `data-model.md`, `contracts/`, or `tasks.json`. The new guard's only observable behavior change is on a second `restore()` call, a path with no production call site (confirmed: `FocusBarApp.swift` calls `restore()` exactly once, `:85`). Round 14 already traced all 13 ACs and 6 user stories end-to-end and found the chain intact; nothing in this delta touches an AC-relevant surface, so no re-trace finding applies. No AC regressed.

## Findings (both stage 2 — non-blocking on AC, blocking on the pattern below)

- **[F154]** `SessionPersistenceCoordinator.swift:376-379` misattributes the mechanism that keeps a racing wake inert during `restore()`'s read. It says: "a racing wake can't [trip this branch] either, since `performWakeRealignment` cannot run until this call returns (the guard at the top of this function, round 14, F148)." The guard at the top of `restore()` (`:359`, F148) only blocks a **second** call to `restore()` — it has zero effect during the **first** call's read window, which is the window this paragraph is about. The actual mechanism is `performWakeRealignment`'s own, pre-existing guard (`:560`, `guard hasCompletedRestore else { return }`, established round 11 F128, documented in its own comment at `:548-559` citing F128 by name) — `hasCompletedRestore` is false for the entire duration of the *first* `restore()` call regardless of whether F148's guard exists, so `performWakeRealignment` was already inert during this window three rounds before F148 was written. This is the eighth consecutive round in which a comment-truth fix commit ships a fresh comment-truth defect in the same commit (round-14's own meta-observation counted seven; F149's "fixed" replacement is where the eighth landed).
- **[F155, low]** `App/FocusBarTests/SessionPersistenceLifecycleRaceTests.swift:413-459`, the new regression test for F148. Its state-value assertion (`:455`, `afterSecondRestore == .seconds(1200)`) does not independently discriminate a guard removal: the clock never advances between `realignAfterWake()` and the second `restore()` call, so an un-guarded second call would re-reconcile the identical stale stubbed snapshot (`capturedAt` unchanged, since `DelayedSessionStoring.stubbedSnapshot` is never mutated by a write) against the identical current time, coincidentally recomputing the same 1200s value. Only the write-count assertion (`:456-457`) actually fails without the guard — verified by tracing the arithmetic by hand. Not a false-pass risk today (the write-count assertion is sufficient and does fail correctly), but the state assertion reads as a second independent check when it isn't one.

## Meta-observation

Round 14 counted seven consecutive rounds of a comment-truth fix commit shipping a fresh comment-truth defect, and chose a structural fix (F148's guard) plus a trim specifically to break the pattern. The pattern continued anyway: F149's replacement sentence (this round's F154) cites the wrong guard for the very claim F148 was supposed to make newly unimpeachable. The rationale block at `:369-380` has now been rewritten across five rounds (11, 13, 14, and now 15) and still does not hold up sentence-by-sentence on a clean re-read. This round's fix trims it further per the resolution below, on the same reasoning round 14 gave: the standing narrative is what keeps regenerating the defect, not any one round's carelessness.

## Resolution

Resolved with the user via `AskUserQuestion` (2026-08-08):

- **F154 → fix now.** Correct `:376-379` to cite `performWakeRealignment`'s own guard (`:560`, round 11 F128) as the actual mechanism, not `restore()`'s F148 guard — and trim the surrounding rationale block further, since five rounds of rewriting it in place has not stopped it from regenerating this defect class.
- **F155 → fix now.** Advance the clock again between `realignAfterWake()` and the second `restore()` call so the state assertion would also diverge if the guard were removed, making both assertions in the test genuinely discriminating.

## Gate

**CHANGES REQUESTED** — F154–F155 return to `implement`. Both are cheap, well-cited hygiene items; neither is AC-blocking. Re-review the changed surface afterward.
