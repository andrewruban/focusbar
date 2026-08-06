# Review (round 9) — session-persistence — 2026-08-06

**Verdict: CHANGES REQUESTED**

| | |
|---|---|
| Scope | `git diff 6d5870e..HEAD` on `sdd/session-persistence` — 57 commits, since round 8 adds `83ea9fc` (F80–F84) and `2ad67bc` (F85–F87) |
| Reviewers | two clean-context `sdd:reviewer` passes (opus, effort high): stage-1 whole-AC-set trace + round-8 closure re-verification; stage-2 concurrency/comment-truth/test-adequacy |
| Baseline read | `spec.md`, `sad.md`, `data-model.md`, `test-plan.md`, `tasks.json`, `adr/0001`–`0005`, `CONTEXT.md`, review records rounds 1–8, `TimerEngine.swift`, `SessionController.swift`, `AppLifecycleObserver.swift`, `FocusBarApp.swift` |
| Findings | 11 (4 stage-1: F88–F91; 7 stage-2: F100–F106) |
| Gate | `make test` green (86 + 24 package, 143 app); `make vet` clean; 8 consecutive full-gate runs, 0 failures |

## Round-8 closure verdicts

| # | Verdict | Note |
|---|---|---|
| F80 | **CLOSED** | `drainPendingOperations()` loops both chains against a drained-tail comparison; terminates; new test detects the mutation order-independently (both resume orders land on `.focus(1500)` under the mutation). |
| F81 | **PARTIAL → F88, F89** | Sleep replaced by a real `onDrainBegan` handshake, but the detector's discrimination still turns on which of two tasks the runtime resumes first. |
| F82 | **CLOSED** | Compile-probed under `-swift-version 6`: `Task` `Equatable`/`Hashable` confirmed; generation counter and both increments deleted. |
| F83 | **PARTIAL → F90** | The premise was *removed* (the setup that made `lastAttemptedSnapshot` matter), not *asserted*, which is not what F83 asked for. |
| F84 | **CLOSED** | Cites `drainPendingOperations()` by name; qualifies the absolute. |
| F85 | **CLOSED for its reported shape, residual → F91, F103** | The idle-start guard genuinely blocks the reported mutation; a real live-focus-cancelled-during-read case (the scenario the guard's own doc claims to cover) is untested (F102), and the counter it relies on is both over- and under-inclusive in adjacent ways (F91, F103). |
| F86 | **CLOSED** | Rule stated; both opt-in sites match it. |
| F87 | **CLOSED** | `.gitignore` entry present; `.claude/` fully ignored. |

## Findings

### Stage 1 — AC-relevant

- **[F88]** F72's regression test still false-passes ≈1 run in 20: `controller.tick()` + `finishOvertime()` chains **three** store writes, not two, so with `slowWrites: 2` the record write falls outside the slow budget and whichever awaiter of chain-task #1 the runtime resumes first decides whether the bug is caught. `App/FocusBarTests/SessionPersistenceLifecycleRaceTests.swift:444-446,478-479`; AC-06b.
- **[F89]** The comment justifying `slowWrites: 2` states a 3-write sequence; the actual sequence is 4 writes (start → overtime transition → record → flush), and `recordDelay` is dead in this case. `SessionPersistenceLifecycleRaceTests.swift:436-439`; AC-06b. Ninth consecutive round with an untrue comment on this surface.
- **[F90]** F73's regression test no longer asserts the flush wrote anything — its green cannot distinguish "flush persisted the realigned state" from "flush persisted nothing," because the fix removed the setup that made `lastAttemptedSnapshot != nil` instead of asserting `savedSnapshots.count` grew, as F83 asked. `SessionPersistenceLifecycleRaceTests.swift:569-599`; AC-02.
- **[F91]** `liveInputGeneration` is bumped by every tick (`SessionController.swift:109-112` calls `onStateChange` unconditionally; the coordinator bumps the counter before the transition early-out), not only by genuine Engineer input — so a routine tick landing inside a wake's read makes `performWakeRealignment` bail out, and flow 3 ("wake realigns the session") silently never runs for that wake. **Verified independently: benign in practice** — `TimerEngine.tick()` (`Packages/FocusCore/Sources/FocusCore/Engine/TimerEngine.swift:107-109`) computes elapsed from wall-clock `clock.now - anchoredAt`, so the engine's own regular tick loop re-anchors correctly across arbitrarily long sleeps independent of whether wake's own reconcile ran, and any completion the tick emits still reaches disk via the ordinary transition-write chain. The defect is real (architecture/comment fidelity — flow 3 doesn't run as `sad.md` describes, and the guard's doc claims it fires only for actions "by the Engineer," which is false) but does not appear to cost an AC on its own. `SessionPersistenceCoordinator.swift:224,474`; AC-02.

### Stage 2 — concurrency, comment truth, test adequacy

- **[F100]** The F80 fix leaves the identical defect shape one statement later: after `drainPendingOperations()` returns, `flushBeforeExit`'s own write (`SessionPersistenceCoordinator.swift:524-526`) suspends with nothing watching `pendingWake`. **Verified independently**: the accepting comment at `:511-515` calls this window "materially smaller… a single fast store call, not a disk read" — but `FocusBarApp.swift:104-114` documents that the identical call is bounded by a 5 s stall timeout specifically because "a stuck volume is a more common failure moment AT QUIT than at launch." The residual is therefore up to 5 s wide, not negligible. AC-02, AC-01.
- **[F101]** `hasSeenLiveInput` is now redundant — verified by grep, it is set at exactly one site (`:223`), unconditionally alongside `liveInputGeneration += 1`, and read at exactly one site (`:308`) as `hasSeenLiveInput || state != .idle`; the two are equivalent (`hasSeenLiveInput ⟺ liveInputGeneration > 0`) always. The same argument F82 used to delete the generation counter applies here.
- **[F102]** F85's only regression test (`SessionPersistenceLifecycleRaceTests.swift:637-664`) seeds an idle stub and starts from idle — the sub-case a plain `state != .idle` check would already catch — not the discriminating case the guard's own doc claims to need (a session already running, cancelled during the read). AC-07.
- **[F103]** Mirror-image gap of F64: `liveInputGeneration` is never bumped during a *controlled* reconcile (`isApplyingControlledReconcile` gates the closure that bumps it), so if a wake's reconcile runs before a concurrent launch-restore's read completes, `restore()`'s `:308` guard sees non-idle state and returns without ever queuing `.restoreBanner` — the Engineer's session is correctly resumed but never confirmed. **Verified structurally reachable**: `FocusBarApp.swift:72` installs the wake observer before `:85` starts the restore task, and the restore read is budgeted at up to 500 ms (spec §6), so a wake notification landing in that window is a real, if narrow, timing coincidence (e.g., a login-item launch racing a system wake). AC-01.
- **[F104]** Ninth consecutive round with an untrue comment: `SessionPersistenceCoordinator.swift:67-72` claims the drain "has already emptied both chains" (contradicted by the file's own `:125-126`, which says `pendingWrite` is never reset to nil) and that the flush's write "cannot link onto this chain" (it could, via `chainedThrowing`, same as restore/wake do). `FocusBarApp.swift:102-103` also still describes the flush as draining only `pendingWrite`, pre-dating the `pendingWake` addition.
- **[F105]** The F83 fix's replacement comment (`SessionPersistenceLifecycleRaceTests.swift:574-576`) states the guard is satisfied by "the wake's own write… landing," but `lastAttemptedSnapshot` is actually set by the reconcile, before the write is even attempted (`:483`) — the comment describes the wrong mechanism, so the test's premise is still only narrated, not correctly narrated. AC-02.
- **[F106]** `onDrainBegan` (`SessionPersistenceCoordinator.swift:81`) lacks `@ObservationIgnored`, unlike the repo's precedent for the identical seam shape (`SessionController.swift:29`) — routes a per-drain `access(keyPath:)` through the observation registrar the popover is subscribed to. Cosmetic, but a one-token deviation introduced in this same diff. (Also independently flagged by the stage-1 reviewer as a nit.)

## AC coverage (unchanged from round 8 except where noted)

All 13 ACs trace end-to-end to code and test across the `desktop-app` surface; no user story or AC dropped out of the chain. AC-02 and AC-06b move to **PARTIAL** this round (F88–F91, F100, F103); every other AC is SATISFIED. Full per-AC table is in each reviewer's report (reproduced in the agents' output, omitted here for length — both tables agree with round 8's except for AC-02/AC-06b).

## Checked and clean

`drainPendingOperations` terminates and cannot deadlock (no `pendingWrite` task ever awaits `pendingWake`). ADR-0002/0004/0005 hold on the changed surface. `data-model.md`/`contracts/` untouched; `timer-core` consumed read-only. No test disabled, skipped, or weakened. No `print`/`os_log`/`NSLog` anywhere in the changed packages — §6.1 privacy holds. `.gitignore`/`project.yml`/entitlements/`Makefile` coherent. §8-deferred F18–F20 remain deferred by decision.

## Resolution

All 11 findings → **fix now** (Tech Lead, 2026-08-06). None deferred, none dismissed.

- **F100** — fix by looping guard+write+redrain: extend the exit path so a wake starting during
  the flush's own final write is caught by re-checking `pendingWake` afterward, closing the window
  completely rather than accepting the ~5 s residual.
- **F103, F91** — fix both: F103 costs a real (if narrow) AC-01 violation (a silently unconfirmed
  restore); F91 is cheap to fix alongside it since both touch `liveInputGeneration`'s bump site.
- **F88, F89, F90, F101, F102, F104, F105, F106** — fix all now, matching every prior round's
  resolution pattern (rounds 1–8 were 100% fix-now). Detector fixes (F88, F90, F102) protect the
  AC-relevant fixes above from silently regressing; hygiene fixes (F89, F101, F104, F105, F106) are
  cheap and well-cited.

## Gate

**CHANGES REQUESTED** — F88–F91, F100–F106 return to `implement`. Ship is blocked until all 11 are
green, prioritizing F100 (AC-02 residual data-loss window) and F103 (AC-01 missing confirmation)
first. Re-review the changed surface afterwards.
