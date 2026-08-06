# Review (round 6) — session-persistence — 2026-08-06

**Verdict: CHANGES REQUESTED**

| | |
|---|---|
| Scope | `git diff 6d5870e..HEAD` on `sdd/session-persistence` — 46 commits, 53 files, +6376 / −65 |
| Reviewers | two clean-context `sdd:reviewer` passes (opus, effort high): stage-1 AC trace, stage-2 quality (re-dispatched once after a mid-response API error) |
| Baseline read | `spec.md`, `sad.md`, `data-model.md`, `test-plan.md`, `tasks.json`, `adr/0001`–`0005`, `CONTEXT.md`, review records rounds 1–5, `timer-core/contracts/public-api.md`, AC-08 evidence, `Makefile`, `project.yml` |
| Findings | 8 (5 stage-1, 3 stage-2) — 8 fix now, 0 deferred, 0 dismissed |
| Gate | `make test` green (86 + 24 package, 137 app); `make vet` clean; 10 consecutive full-gate runs, 0 failures |

Round 5's ten findings (F54–F63) are **eight closed cleanly**; **two are not genuinely closed**
(F57, and F54 with a residual). R25–R27 introduced two regressions on top of that (F65, F69),
mirroring the pattern in rounds 2, 3 and 5 — only round 4 introduced none.

**The stage-1 reviewer built an exhaustive interleaving matrix** for the launch-read window (13
rows) after two consecutive rounds each found a pre-existing bug there (F45, F54). Twelve rows are
covered; row 10 (a wake landing during the read) and row 13 (start + wake together) are not — both
are F64's gap.

**F66 is the sixth consecutive round in which a comment overclaims — and this one is the worst
yet.** The `pendingWrite` block was rewritten in R23, corrected again in R27 specifically to
"stop overclaiming" and to be "checked by grep instead of trust," with prose stating it is
"cross-checked against the source." Verified directly: **every one of its four line citations was
wrong**, and one of them (`:364`) named a write that *is* on the chain — the exact inverse of the
claim attached to it.

## AC coverage

| AC | Code | Test | Verdict |
|---|---|---|---|
| AC-01 | `SessionPersistenceCoordinator.swift:200-296`; `FocusBarApp.swift:62-90,140-153` | `CompositionPersistenceTests.swift:54-201` | SATISFIED |
| AC-02 | `:333-375`; `AppLifecycleObserver.swift:18-32` | `SessionPersistenceHistoryAndSleepTests.swift:56-108` | **PARTIAL — F64, F65** |
| AC-03 | `SessionStore.swift:43-64,148-175` | `SessionPersistenceHistoryRoundTripTests.swift:34-136` | SATISFIED |
| AC-04 | `:204-296` | `SessionPersistenceRestoreMatrixTests.swift:89-107` | SATISFIED |
| AC-05 | `:297-324`; `SessionStore.swift:23-34` | `SessionPersistenceUnrestorableResetTests.swift:41-179` | SATISFIED (F67 is test-quality, not AC) |
| AC-05b | `:443-456`; `SessionStore.swift:66-79` | `SessionPersistenceCoordinatorTests.swift:254-267` | SATISFIED |
| AC-06 | `SessionStore.swift:43-64`; `StoredFocusSession.swift:8` | `SessionPersistenceRestoreMatrixTests.swift:217-227` | SATISFIED |
| AC-06b | `SessionStore.swift:57-63` | `SessionPersistenceRestoreMatrixTests.swift:187-214` | SATISFIED |
| AC-07 | `StoredLiveSnapshot.swift:5-10,16`; coordinator `:224` | `SessionPersistenceLifecycleRaceTests.swift:252-278` | SATISFIED (residual → F64 shares root cause) |
| AC-08 | `FocusBar.entitlements:5`; `FocusBarApp.swift:180-199,253-255` | evidence report; `CompositionDegradedStoreTests.swift:43-73` | SATISFIED |
| AC-09 | `:239-241` | `SessionPersistenceRestoreMatrixTests.swift:43-159` | SATISFIED |
| AC-09b | engine clamp, unmodified | `SessionPersistenceRestoreMatrixTests.swift:69-73` | SATISFIED |
| AC-10 | `:462-485`; `FocusBarApp.swift:191-198` | `SessionPersistenceWriteFailureTests.swift`; `CompositionDegradedStoreTests.swift:75-112` | SATISFIED |

**All eight §6 NFRs measured.** Use-case trace clean: every §4 story reaches ≥1 AC, a §6 flow, code
and a real test — US-03 carries F64/F65's gap.

**Contract fidelity holds** — ADR-0001 through ADR-0005, `data-model.md` field-for-field, frozen
`timer-core` API consumed read-only.

## Launch-read-window interleaving matrix (from the stage-1 pass)

13 interleavings enumerated for an event landing while `restore()`'s disk read is in flight. 11 are
correct and tested. Two are not:

| # | Event | Behaviour | Correct? | Covered? |
|---|---|---|---|---|
| 10 | a wake notification | `realignAfterWake` reconciles + writes; `restore()` then re-reconciles the stale pre-wake read and re-emits the same completion (deduped only by `@Attribute(.unique)`) | ⚠ | **uncovered — F64** |
| 13 | start a focus **and** a wake | flag set, restore skips; wake then reads a row that may predate the start's in-flight write | ⚠ | **uncovered — F65** |

## Findings

### Stage 1 — fix now

- **[F64] `hasSeenLiveInput` does not subsume the state check it replaced — a wake during the
  launch read reconciles a stale row** — `App/FocusBar/Session/SessionPersistenceCoordinator.swift:221-224`
  against `:136-140`; AC-02, AC-01. The comment claims "whenever `hasSeenLiveInput` is false the
  engine cannot have left `.idle` at all (every transition sets it before changing state)". Both
  halves are false, verified against the source: (a) `attach`'s closure returns early whenever
  `isApplyingControlledReconcile` is true, so `realignAfterWake`'s own reconcile call
  (`controller.reconcile(snapshot)` inside the wake path) moves the engine out of `.idle` **without**
  setting the flag; (b) `SessionController.refresh()` assigns `state` *then* fires `onStateChange` —
  the flag is set after the state change, not before. A `NSWorkspace.didWakeNotification` landing
  inside the launch read window (the observer is live before `wirePersistence`'s `restored` Task is
  even spawned) reaches `restore()` with `hasSeenLiveInput == false` and a non-idle engine, so
  `restore()` re-reconciles the stale pre-wake snapshot and re-emits the same completion — currently
  benign only because the record id happens to be `@Attribute(.unique)`, not because the coordinator
  makes it safe. No test posts a wake during a `restore()` read. **Fix:** restore the disjunction
  round 5 actually specified — `if hasSeenLiveInput || !isIdle { … }` — and correct the two false
  clauses in the comment.
- **[F65] A wake landing during an in-flight transition write can reconcile a stale stored row over
  the live session** — `App/FocusBar/Session/SessionPersistenceCoordinator.swift:344-350` with
  `:191-196`; AC-02, AC-10. `freshestSnapshotForWake()` falls back to `lastAttemptedSnapshot` only
  when `consecutiveFailures > 0`. The store lags the engine equally while a write is merely
  *outstanding* (not failing), and `realignAfterWake` — unlike `flushBeforeExit`, which awaits
  `pendingWrite` for exactly this reason — never drains the chain before reading. Reachable
  sequence, all `@MainActor`: pause (write W1 in flight) → resume (W2 chained, blocked awaiting W1)
  → wake's `loadLiveSnapshot()` lands on the store actor behind W1 but ahead of W2 → the read returns
  W1's stale `.paused` payload → `reconcile` undoes the resume → W2 then writes the now-clobbered
  state, losing the Engineer's action from memory **and** disk. The F06 symptom on the in-flight
  branch rather than the failing branch; `SessionPersistenceWakeSafetyTests.swift:16-41` covers only
  `consecutiveFailures > 0`. Pre-existing since T8; missed by all six rounds. **Fix:**
  `await pendingWrite?.value` as the first statement of `realignAfterWake()`, mirroring
  `flushBeforeExit`.
- **[F66] The `pendingWrite` comment R27 rewrote specifically to end comment-truth findings cites
  four line numbers, all wrong** — `App/FocusBar/Session/SessionPersistenceCoordinator.swift:59-66`;
  n/a (comment truth — sixth consecutive round: F39 → F46 → F50 → F57 → F60 → this). Claimed
  `dismissNotice` `:405`, `checkHistoryForDamage` `:415`, `queueNotice` `:445`, `flushBeforeExit`
  `:364`; verified actual: `:437`, `:447`, `:477`, `:396`. Worse, `:364` in the committed tree names
  `try await self.store.recordCompletedFocus(emitted, advancingTo: advanced)` inside
  `realignAfterWake`'s `chainedThrowing` closure — a write that **is** on the chain, the exact
  inverse of what the bullet claims about that line. The R27 commit body repeats the same wrong
  numbers. **Fix:** cite by function name only — line numbers in a comment describing code below it
  shift on every edit to the comment itself.
- **[F67] `freshCorruptionIsReportedAgain`'s stated premise is a no-op** —
  `App/FocusBarTests/SessionPersistenceUnrestorableResetTests.swift:169`; AC-05. `restore()`'s
  unrestorable branch carries the notice inside the reset write and never sets `pendingNotice` in
  memory on success, so at the point of the call `first.pendingNotice` is `nil` and
  `dismissNotice()` returns immediately at its own `guard let notice`. The row's flags are actually
  cleared by the subsequent `seedCorruptSnapshot`'s upsert onto the singleton row, not by the
  dismissal. The final assertion still holds for a real reason, but the case is green whether or not
  dismissal interacts correctly with a fresh corruption — the "dismissed, then re-corrupted" premise
  in the test's name is not exercised. **Fix:** `await first.refreshPendingNotice()` before
  `first.dismissNotice()`, matching the sibling test.
- **[F68] F56 is only half-closed — the quit can still hang on the write side** —
  `App/FocusBar/FocusBarApp.swift:148-150` with
  `App/FocusBar/Session/SessionPersistenceCoordinator.swift:386,396`; spec §3 vs §6.
  `awaitWithTimeout` bounds the launch *read*; `await coordinator.flushBeforeExit()`, called
  immediately after, is unbounded — and it makes the same blocking SwiftData call the read's timeout
  comment describes as uninterruptible by cooperative cancellation. On a locked or stalled volume at
  quit (the more common failure moment than at launch), `reply(true)` is never called and the app is
  still unquittable — the exact defect F56 was raised to prevent, one line later. The new test only
  exercises the read side. **Fix:** apply the same timeout bound around the flush (or wrap the whole
  `terminate` body in one bound); a lost final write is the trade-off already accepted for the read.

### Stage 2 — fix now

- **[F69] F61's fix desynchronised `snapshotWriteCount` from `savedSnapshots` for record writes** —
  `App/FocusBarTests/SessionPersistenceLifecycleRaceTests.swift:107-113` against `:88-91`; n/a.
  `recordCompletedFocus` now appends to `savedSnapshots` but does not increment
  `snapshotWriteCount` and ignores `slowWrites` — `writeDelay` applies to every record write
  unconditionally. `slowWrites`' documented contract ("only the first N snapshot writes are slow")
  is silently false the moment a test combines it with a record write; no current test does, but
  it's the same asymmetry class F61 was raised to close, half-fixed. **Fix:** move the
  `snapshotWriteCount` increment and the `isSlow` gate into a shared helper both write methods call.
- **[F70] The F56 test leaks two Tasks and a never-resumed continuation; its `.cancel()` reads as
  cleanup but is not** — `App/FocusBarTests/CompositionPersistenceTests.swift:220-222,237`; n/a.
  `stuckRestore` wraps a bare `withCheckedContinuation` whose continuation is discarded — not
  cancellation-aware, so `stuckRestore.cancel()` cannot make it finish. It (and `awaitWithTimeout`'s
  matching child Task) stay suspended for the life of the test-host process. Harmless to the gate,
  but this bundle has spent four rounds removing exactly this shape of immortal-task nondeterminism,
  and the trailing `.cancel()` misleadingly implies teardown. **Fix:**
  `withTaskCancellationHandler` (or a stored continuation `cancel()` can resume) so the Task is
  genuinely reclaimable; drop or correct the `.cancel()` line.
- **[F71] The consolidated builder's doc misattributes its own predecessor's location** —
  `App/FocusBarTests/Support/SnapshotBuilders.swift:6`; n/a. Says "`makeSnapshot` (this file,
  `schemaVersion` hardcoded to the literal `1`)" — that copy lived in
  `SessionPersistenceCoordinatorTests.swift` before R27 deleted it from there; `SnapshotBuilders.swift`
  is new in R27. Trivial, rides along with F66/F67's pass rather than its own task. **Fix:** "formerly
  in `SessionPersistenceCoordinatorTests.swift`".

### F54–F63 closure verdicts

CLOSED: F55 (mutation-proven — `stateAtReply` captured inside the reply closure genuinely
distinguishes guard-1 presence), F58, F59, F60, F61 (no collateral on existing tests, though its own
follow-on gap is F69), F62 (39 call sites checked, no meaning changed), F63.
**PARTIAL:** F54 (the ghost itself is gone; the subsumption argument used to justify the fix is
false — see F64/F65), F56 (bounds the read only — see F68).
**NOT CLOSED:** F57 (the fix corrected the count but every citation is wrong — see F66).

### Checked and clean

`awaitWithTimeout`/`ResumeOnce` is sound on every axis checked: double-resume impossible, no
continuation leak on the winning path, `Task.sleep` inside a plain `Task {}` does not inherit
cancellation so no premature firing, `@MainActor` isolation correct, and the rejection of
`withTaskGroup` in its own comment is verified correct (a group joins every child before returning,
which would still block on a non-cooperating stuck read). `terminateRestoreTimeout = 5s` cannot skip
an owed write on a healthy-but-slow machine — traced all three post-timeout interleavings; guard 2
declines to write when nothing is owed, and writes the live state when something is. The
`makeSnapshot` consolidation is correct across all 39 call sites — every version-sensitive site
passes its schema version explicitly. No test disabled, skipped, weakened, or given
`withKnownIssue` by R25–R27. Module boundaries, §6.1 privacy, and repo hygiene unaffected. §8-deferred
F18–F20 remain deferred by decision.

## Resolution

All 8 findings (F64–F71, with F71 riding along) → **fix now** (Tech Lead, 2026-08-06). None
deferred, none dismissed.

## Gate

**CHANGES REQUESTED** — F64–F71 return to `implement`. Ship is blocked until F64, F65, F66 and F68
are green (AC-02/AC-07/comment-truth/§6 durability), with F67, F69, F70, F71 in the same pass.
Re-review the changed surface afterwards.
