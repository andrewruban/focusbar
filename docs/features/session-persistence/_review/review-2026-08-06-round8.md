# Review (round 8) — session-persistence — 2026-08-06

**Verdict: CHANGES REQUESTED**

| | |
|---|---|
| Scope | `git diff 14e4984..HEAD` on `sdd/session-persistence` — 55 commits, 55 files, +7148 / −65 |
| Reviewers | two clean-context `sdd:reviewer` passes (opus, effort high): stage-1 AC trace, stage-2 quality |
| Baseline read | `spec.md`, `sad.md`, `data-model.md`, `test-plan.md`, `tasks.json`, `adr/0001`–`0005`, `CONTEXT.md`, review records rounds 1–7, `timer-core/contracts/public-api.md`, `Makefile` |
| Findings | 8 (2 stage-1, 6 stage-2) — 8 fix now, 0 deferred, 0 dismissed |
| Gate | `make test` green (86 + 24 package, 143 app); `make vet` clean; 10 consecutive full-gate runs, 0 failures |

**F74 is confirmed closed by independent re-verification.** The stage-1 reviewer re-ran the decisive
mutation itself — deleted `restore()`'s guard, confirmed the F16 and F54 regression tests both fail
again, restored the file, re-ran the suite green. The regression net two rounds built is genuinely
back.

**R31, R33 and R34 are clean. R32 introduced one new production defect (F80) and two weak tests.**

**F80 is the round's most instructive finding: it is the same defect class R32 fixed, one line
away, in the same commit.** R32 established that "a single await is not enough" and replaced
`await pendingWrite?.value` with a looping `drainPendingWrite()` — then gave its brand-new
`pendingWake` handle a single `await pendingWake?.value` directly above it.

## AC coverage

| AC | Code | Test | Verdict |
|---|---|---|---|
| AC-01 | `SessionPersistenceCoordinator.swift:226-356`; `FocusBarApp.swift:61-90` | `CompositionPersistenceTests.swift:80`; lifecycle races `:158,:238` | SATISFIED (F74 net verified live) |
| AC-02 | `:365-436`; `AppLifecycleObserver.swift:24-31` | `SessionPersistenceHistoryAndSleepTests.swift:54,82`; lifecycle `:359,:469` | **PARTIAL — F80, F83, F85** |
| AC-03 | `SessionStore.swift:43-79` | `SessionPersistenceHistoryRoundTripTests.swift:34,138` | SATISFIED |
| AC-04 | `:260-315` | `RestoreMatrixTests.swift:89` | SATISFIED |
| AC-05 | `:327-354`; `SessionStore.swift:23-34` | `UnrestorableResetTests.swift:41-179` | SATISFIED |
| AC-05b | `:512-525`; `SessionStore.swift:66-79` | `CoordinatorTests.swift:254` | SATISFIED |
| AC-06 | `StoredFocusSession.swift:8`; single `save()` | `SessionStoreTests.swift:316`; `RestoreMatrixTests.swift:217` | SATISFIED |
| AC-06b | `SessionStore.swift:48-63`; drain `:86-92,:455` | lifecycle `:431` | **PARTIAL — F81 (detector unreliable)** |
| AC-07 | `SessionStore.swift:113-127`; guard `:254` | `CancelExitTests.swift:12`; lifecycle `:278` (mutation-confirmed live) | SATISFIED — F85 residual |
| AC-08 | `FocusBar.entitlements`; `FocusBarApp.swift:200-219` | `CompositionDegradedStoreTests.swift:43`; evidence report | SATISFIED |
| AC-09 | `:269-271` | `RestoreMatrixTests.swift` (15 rows) | SATISFIED |
| AC-09b | engine clamp, untouched | `RestoreMatrixTests.swift:69` | SATISFIED |
| AC-10 | `:531-535`; `markStoreNotDurable :475` | `WriteFailureTests.swift`; `CompositionDegradedStoreTests.swift:75` | SATISFIED |

**Contract fidelity holds** on the changed surface: ADR-0002's single `context.save()`, ADR-0004's
single write path, ADR-0005's notice-rides-the-write. `data-model.md` unchanged. Frozen `timer-core`
API consumed read-only. No test disabled, skipped or weakened by R31–R34.

## Findings

### Stage 1 — fix now

- **[F80] `flushBeforeExit` awaits `pendingWake` ONCE — a wake starting during the drain reopens
  F73's loss** — `App/FocusBar/Session/SessionPersistenceCoordinator.swift:451` with `:455`,
  `:461-465`; AC-02, AC-01. Found independently by both reviewers. The flush reads `pendingWake`
  once, then suspends for the whole of `drainPendingWrite()` (and again for its own write).
  `AppLifecycleObserver` spawns an independent `Task` per wake notification, so during that
  suspension a wake can start, set `pendingWake`, and enter `freshestSnapshotForWake()` — where
  nothing is on `pendingWrite`. The flush's drain loop sees an unchanged generation, exits, passes
  the guard, and writes the un-realigned pre-wake `controller.snapshot()` stamped `capturedAt = now`;
  the wake's own write need not land before the process exits, so the next launch reconciles ~0
  elapsed and the whole sleep is silently lost — the AC-02 desync, in the mirror ordering (⌘Q first,
  wake second) of the one F73 fixed. `flushDuringWakeReadDoesNotDiscardRealignment` covers only
  wake-then-quit. **Fix (agreed):** one `drainPendingOperations()` looping `pendingWake` **and**
  `pendingWrite` together until neither moves; add a case posting the wake after the flush is
  provably past its first await. Also drop the "so it can never persist the un-realigned pre-wake
  state" absolute at `:448-450`, which is untrue as written.
- **[F81] R32's F72 regression test is a timing guess that can false-pass** —
  `App/FocusBarTests/SessionPersistenceLifecycleRaceTests.swift:448`; AC-06b. The case depends on the
  flush `Task` having reached its drain before the completion is chained — a 60 ms sleep, not a
  handshake; the same idiom F31/F53/F58/F77 were each raised to remove, reintroduced by the fix.
  **Measured, not inferred:** the stage-1 reviewer saw it pass 1 of 3 full-suite runs with F72's bug
  reintroduced; this reviewer measured 0 of 6; R32's own commit message records one. Combined ≈1 in
  9. It is the only test covering AC-06b's chained-during-drain case. **Fix:** replace the sleep with
  a real signal (a `@testable` hook on drain entry, or a store-double gate), assert the premise
  explicitly, then require the single-await mutation to fail 5/5 whole-suite runs.

### Stage 2 — fix now

- **[F82] The `pendingWriteGeneration` doc states a false fact about the language, and the state it
  justifies is therefore unnecessary — eighth consecutive round with an untrue comment** —
  `App/FocusBar/Session/SessionPersistenceCoordinator.swift:73`. The comment reads "`Task` has no
  public identity/equality API, so a generation counter is the simplest correct way…". **Verified
  false by compiling under `-swift-version 6`:** `Task` conforms to both `Equatable` and `Hashable`
  (`b == a` → `true`; `Set<Task<Void, Never>>` works). The loop is directly expressible as
  `while let tail = pendingWrite, tail != drained { drained = tail; await tail.value }`, which
  removes the counter, the `0`-sentinel subtlety, and an unenforced invariant ("every
  `pendingWrite =` must be preceded by `+= 1`") now spread over two sites. The current loop is
  correct, but only because both sites happen to obey it. **Fix:** compare `Task` identity; delete
  `pendingWriteGeneration` and both increments; correct the comment.
- **[F83] R32's F73 test can pass vacuously — its premise rests on two bare sleeps and is never
  asserted** — `App/FocusBarTests/SessionPersistenceLifecycleRaceTests.swift:486-489`; AC-02. The
  `start`/`cancel` + `sleep(20 ms)` pair exists only so `lastAttemptedSnapshot != nil` when the
  flush runs. That field is assigned inside the *chained* `performTransitionWrite`, so on a loaded
  host the sleeps can elapse before it is set; the flush then returns early at its guard, writes
  nothing, `savedSnapshots.last` is the wake's own write, and the case passes green **whether or not
  the fix is present**. **Fix:** use the store handshake and assert the premise — capture
  `savedSnapshots.count` before the wake and require it to have grown.
- **[F84] The `pendingWrite` doc still cites the removed expression and asserts the invariant F72
  disproved** — `App/FocusBar/Session/SessionPersistenceCoordinator.swift:68`. "it runs only after
  `await pendingWrite?.value` has already emptied the chain, so there is nothing left to append to"
  — the call is now `drainPendingWrite()`, and "nothing left to append to" is precisely the false
  premise F72 was raised against. The file's own convention is to cite by function name. **Fix:**
  cite `drainPendingWrite()` and state the honest property — the flush's write is off-chain and
  ordered only against what the drain observed.
- **[F85] The wake's read window has no live-input guard, unlike `restore()`'s** (pre-existing) —
  `App/FocusBar/Session/SessionPersistenceCoordinator.swift:405-415` against `:254`; AC-01, AC-07.
  `performWakeRealignment` reconciles whatever `freshestSnapshotForWake()` returned,
  unconditionally. A focus the Engineer starts *during* that read is clobbered by the pre-sleep
  snapshot, and the wake's own chained write then persists the clobbered state — the F16/F54 shape
  on the wake path. The window is narrower than the launch read's, which is presumably why eight
  rounds have not hit it. **Fix:** reuse `restore()`'s test — skip the reconcile if live input
  arrived after the read began.
- **[F86] `readsOwnWrites` names a property every real store has, and its doc gives no selection
  rule** — `App/FocusBarTests/SessionPersistenceLifecycleRaceTests.swift:40` with `:94-104`. The
  flag's genuine meaning is *when the read samples its row* — at call time (`false`) or at
  completion (`true`) — both physically realistic for a real SQLite read whose latency the delay
  models. The doc explains it entirely via which two tests it broke, so a new case has no principle
  to pick by; R32's own message records exactly that mistake being made and caught by hand.
  **Fix:** rename (e.g. `samplesRowAtCompletion`) and state the rule.
- **[F87] `.claude/` is untracked and not ignored** — `.gitignore` has no entry, and
  `.claude/settings.local.json` is present; one `git add -A` from being committed. **Fix:** add the
  entry.

### F72–F79 closure verdicts

**CLOSED:** F74 (independently mutation-re-verified: F16 + F54 both fail with the guard deleted;
`readsOwnWrites` opted into at exactly two sites, both load-bearing), F75 (`isCancelled` set before
the resume and checked before installing, all inside the actor; ordering pinned by a dedicated
case), F76, F77, F78 (composite 10 s bound stated and accurate — the two `awaitWithTimeout` calls
are genuinely sequential), F79 (`isIdle` gone repo-wide; substitution behaviour-identical).
**PARTIAL:** F72 (production fix correct and terminating — generation incremented at both and only
`pendingWrite` assignment sites, no `await` between increment and assignment, `lastDrainedGeneration
= 0` correct since `pendingWrite != nil` implies generation ≥ 1 — but its regression test is
unreliable → F81), F73 (reported shape closed; mirror shape open → F80).

### Checked and clean

No deadlock in `flushBeforeExit → pendingWake → drainPendingWrite` — no `pendingWrite` task ever
awaits `pendingWake`, so the graph is acyclic. The wake wrapper's `[weak self]` drop is a benign
no-op (`AppDelegate` retains the coordinator). Module boundaries, §6.1 privacy (no snapshot payload
or title reaches a log or comment) and the rest of repo hygiene are unaffected. §8-deferred
F18–F20 remain deferred by decision.

## Resolution

All 8 findings → **fix now** (Tech Lead, 2026-08-06). None deferred, none dismissed. F81 carries an
explicit re-verification requirement: the single-await mutation must fail **5/5 whole-suite** runs
before F72's protection is treated as reliable.

## Gate

**CHANGES REQUESTED** — F80–F87 return to `implement`. Ship is blocked until F80 (AC-02 sleep loss),
F81 and F83 (the two unreliable detectors) are green, with F82, F84–F87 in the same pass. Re-review
the changed surface afterwards.
