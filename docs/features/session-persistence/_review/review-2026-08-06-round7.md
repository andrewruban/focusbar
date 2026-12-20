# Review (round 7) — session-persistence — 2026-08-06

**Verdict: CHANGES REQUESTED**

| | |
|---|---|
| Scope | `git diff 14e4984..HEAD` on `sdd/session-persistence` — 50 commits, 54 files, +6773 / −65 |
| Reviewers | two clean-context `sdd:reviewer` passes (opus, effort high): stage-1 AC trace, stage-2 quality |
| Baseline read | `spec.md`, `sad.md`, `data-model.md`, `test-plan.md`, `tasks.json`, `adr/0001`–`0005`, `CONTEXT.md`, review records rounds 1–6, `timer-core/contracts/public-api.md`, `Makefile` |
| Findings | 8 (4 stage-1, 4 stage-2) — 8 fix now, 0 deferred, 0 dismissed |
| Gate | `make test` green (86 + 24 package, 140 app); `make vet` clean; 10 consecutive full-gate runs, 0 failures |

**The two reviewers directly contradicted each other on the round's most important question, and the
mutation settled it.** Stage-1 traced all 11 `DelayedSessionStoring` cases and cleared R28's
read-your-writes change as "additive — no earlier round's regression protection was weakened."
Stage-2 said it defused the F16 *and* F54 regression tests. Verified directly by deleting
`restore()`'s guard entirely and re-running the suite:

```
✔ "a focus started while restore is still reading is not clobbered"          ← F16 test, PASSED
✔ "a start-then-cancel during the restore READ does not resurrect..."        ← F54 test, PASSED
✘ "restore() must not reconcile a stale snapshot over a session wake..."     ← only R28's own new test failed
```

**Stage-2 is correct.** Two rounds' worth of AC-01/AC-07 regression protection is silently gone, and
the R28 commit message asserted the opposite in good faith — the safety check performed
("no existing test reads after writing within the same case") missed the *in-flight read* shape,
which is the entire premise of that suite. This is the same class of defect the whole review series
has been chasing, introduced this time by a fix rather than found by one.

R28–R30 introduced **no new production defect**. F64's disjunction is correct, `isIdle(_:)` shadows
nothing, F65's drain cannot deadlock and does not disturb AC-02's elapsed math, and F68's abandoned
flush is safe against torn writes (one `context.save()` ⇒ SQLite rolls back a partial transaction).
The damage is confined to the test net and to two pre-existing windows this round newly exposed.

## AC coverage

| AC | Code | Test | Verdict |
|---|---|---|---|
| AC-01 | `SessionPersistenceCoordinator.swift:202-332`; `FocusBarApp.swift:62-90,152-167` | `CompositionPersistenceTests.swift:69-217` | PARTIAL — F74 (protection defused) |
| AC-02 | `:339-389`; `AppLifecycleObserver.swift:24-31` | `SessionPersistenceHistoryAndSleepTests.swift:54-108`; `SessionPersistenceWakeSafetyTests.swift` | **PARTIAL — F72, F73** |
| AC-03 | `SessionStore.swift:43-79,154-174` | `SessionPersistenceHistoryRoundTripTests.swift` | SATISFIED |
| AC-04 | `:236-296` | `SessionPersistenceRestoreMatrixTests.swift` | SATISFIED |
| AC-05 | `:303-330`; `SessionStore.swift:23-34` | `SessionPersistenceUnrestorableResetTests.swift` | SATISFIED |
| AC-05b | `:457-470`; `SessionStore.swift:66-79` | `SessionPersistenceCoordinatorTests.swift` | SATISFIED |
| AC-06 | `SessionStore.swift:43-64`; `StoredFocusSession` unique id | `SessionPersistenceRestoreMatrixTests.swift`; `SessionPersistenceHistoryAndSleepTests.swift:82-108` | SATISFIED |
| AC-06b | `SessionStore.swift:48-63` (one `save()`) | crash-injection pair in `SessionPersistenceRestoreMatrixTests.swift` | **PARTIAL — F72** |
| AC-07 | `SessionStore.swift:113-127`; coordinator `:230` | `SessionPersistenceCancelExitTests.swift:12-42`; `SessionPersistenceLifecycleRaceTests.swift:265-291` | PARTIAL — F74 (protection defused) |
| AC-08 | `FocusBar.entitlements`; `FocusBarApp.swift:194-213,267-269` | evidence report; `CompositionDegradedStoreTests.swift` | SATISFIED |
| AC-09 | `:245-247` | `SessionPersistenceRestoreMatrixTests.swift` | SATISFIED |
| AC-09b | engine clamp, unmodified | `SessionPersistenceRestoreMatrixTests.swift` | SATISFIED |
| AC-10 | `:476-499`; `FocusBarApp.swift:41` | `SessionPersistenceWriteFailureTests.swift`; `CompositionDegradedStoreTests.swift` | SATISFIED |

**Contract fidelity holds** on the changed surface: ADR-0002's single-`save()`, ADR-0004's single
write path, ADR-0005's notice-rides-the-write. `data-model.md` unchanged. Frozen `timer-core` API
consumed read-only. No test disabled, skipped or weakened by an assertion change.

## Findings

### Stage 1 — fix now

- **[F74] R28's read-your-writes double silently defused the F16 and F54 regression tests** —
  `App/FocusBarTests/SessionPersistenceLifecycleRaceTests.swift:90` against `:149-178` and
  `:266-290`; AC-01, AC-07 (test integrity). `loadLiveSnapshot()` was changed to return
  `savedSnapshots.last ?? stubbedSnapshot` so F65's drain could be tested. Both defused cases start
  a focus (F54: and cancel it) *while the read is in flight*; the chained write has
  `writeDelay == .zero` and the store actor is free, so the live snapshot lands in `savedSnapshots`
  before the read resumes — and the read now returns **that** instead of the seeded stub. With
  `restore()`'s guard deleted, `reconcile` therefore applies a snapshot identical to the live state
  and both cases still pass. **Verified by mutation** (guard deleted, suite re-run: only R28's own
  new test failed). The R28 commit's safety argument — "no existing test reads after writing within
  the same case" — missed the in-flight-read shape, which is the premise of the entire suite.
  **Fix (agreed):** add `readsOwnWrites: Bool = false` to the double; only the two new F64/F65 cases
  opt in, leaving `stubbedSnapshot` authoritative everywhere else. Then **re-run the guard-deletion
  mutation and require F16 + F54 to fail again** before treating this as closed.
- **[F72] A single `await pendingWrite?.value` is not a drain — a write chained during it is never
  awaited, and at exit that can lose a completed focus while advancing the snapshot past it** —
  `App/FocusBar/Session/SessionPersistenceCoordinator.swift:400` with `:406-410`, same shape at
  `:348`; AC-06b, AC-02, spec §6 "Completed-session durability". `pendingWrite` is read once. That
  `await` releases the main actor, and `SessionController.syncTickLoop`'s tick task can fire in the
  window; a tick expiring a focus with overtime off emits a `FocusSession`, so `attach`'s closure
  appends a **new** `recordCompletedFocus` task the already-returned drain never sees.
  `flushBeforeExit` then writes `controller.snapshot()` — the state already advanced past the
  completed focus — off-chain, returns, and `terminate` replies. The record write may never land:
  the focus is gone **and** no retained snapshot describes it as finishing, which is exactly the
  ordering AC-06b says can only ever cost a duplicate, never a record. The identical hole re-opens
  F65 at the wake site. `exitFlushAwaitsOutstandingRecordWrite` covers only a write chained
  *before* the flush. **Fix:** loop the drain until the tail stops moving, in both
  `flushBeforeExit` and `realignAfterWake`; add a case emitting a completion from inside the drain
  window.
- **[F73] The wake-read window has no equivalent of F45's guards — a ⌘Q inside it discards the
  entire sleep** — `App/FocusBar/Session/SessionPersistenceCoordinator.swift:396-410` against
  `:358-364`; AC-02, AC-01. `realignAfterWake` assigns `pendingWrite` only *after* its read and
  reconcile, so for the whole of `freshestSnapshotForWake()` nothing is on the chain — precisely the
  condition F45 identified for `restore()`. `flushBeforeExit`'s guard is satisfied on any
  post-launch quit, so the flush writes the *un-realigned* engine state stamped `capturedAt = now`.
  If that lands and the wake's own write does not (the process is exiting), the retained row claims
  the pre-sleep state was current at quit time, and the next launch reconciles zero elapsed — the
  entire sleep interval silently lost, the desync AC-02 forbids. Round 6's 13-row interleaving
  matrix covered the launch read only. **Fix:** mirror the launch fix — an `isRealigningAfterWake`
  flag the flush respects, or put the wake's read+reconcile+write inside one `chainedThrowing` so
  `pendingWrite` is non-nil throughout; plus a case quitting after `waitUntilLoadBegins()` on a wake.
- **[F75] `CancellableLatch` has a lost-wakeup race that hangs the suite** —
  `App/FocusBarTests/CompositionPersistenceTests.swift:14-23` with `:236-243,259-260`; n/a.
  `cancel()` resumes `continuation?` and returns; there is no `isCancelled` flag, so if the
  `onCancel` handler's `Task { await latch.cancel() }` reaches the actor before
  `awaitCancellation()` has installed its continuation, the resume is lost forever and the
  `await stuckRestore.value` added in the same commit never returns — the case burns the suite's
  `.timeLimit(.minutes(1))` and reports a timeout instead of a result. Flagged independently by both
  reviewers. It survives today on scheduling luck (≥30 ms before the cancel), the same
  "green because the timing worked out" shape F31, F53 and F58 were each raised to remove — re-entered
  through the fix for F70. **Fix:** `private var isCancelled = false`; `cancel()` sets it before
  resuming; `awaitCancellation()` returns immediately when already set.

### Stage 2 — fix now

- **[F76] Three comments added by R28 state the inverse of what the code does — seventh consecutive
  round** — `App/FocusBarTests/SessionPersistenceLifecycleRaceTests.swift:347-349` and `:324-325`
  against `:85-90`. `:348` reads "This double **never reflects what the coordinator writes**, which
  is exactly the property that makes it a faithful stand-in for 'the disk row lags the engine'" —
  contradicted by `loadLiveSnapshot()` 260 lines above *in the same file*, changed in the same
  commit. The property is not merely absent but inverted: `wakeDrainsPendingWriteBeforeReading`
  passes **because** the double reflects the write; under the comment's claim it could not pass at
  all. Likewise `:324` says `restore()` "reads the SAME stale stub" — it reads the wake's own write.
  A reader trusting either sentence will mis-reason about the only two tests protecting F64/F65.
  **Fix:** state what the double actually does and why each test passes.
- **[F77] R29's new test reintroduces sleep-and-hope and leaks a 3600 s write** —
  `App/FocusBarTests/CompositionPersistenceTests.swift:285` and `:274`. `try await Task.sleep(for:
  .milliseconds(20))` after `controller.start` guesses at what `waitUntilWriteBegins()` determines
  exactly — the idiom rounds 2 and 4 standardised. Separately the abandoned flush `Task` and the
  store's 3600 s sleep survive for the life of the test host — the F70 leak shape, one commit after
  F70 closed. **Fix:** use the handshake; cap or document the deliberate leak.
- **[F78] `terminate`'s worst-case wait is the sum of both bounds, and neither doc says so** —
  `App/FocusBar/FocusBarApp.swift:100,110` with `:160-164`. Both constants justify themselves as
  "10× over the §6 budget" in isolation, but the two `awaitWithTimeout` calls are sequential, so a
  doubly-stuck volume delays `reply(true)` by up to 10 s — the figure that actually matters for the
  "cancelled logout" scenario F56 was raised against. **Fix:** state the composite bound, or share
  one deadline across both waits.
- **[F79] `isIdle(_:)` duplicates the file's existing case abstraction** —
  `App/FocusBar/Session/SessionPersistenceCoordinator.swift:508` against `TimerStateCase` at `:523`.
  The file already has one canonical answer to "which case is this";
  `TimerStateCase(controller.state) != .idle` needs no new symbol. Placement itself is fine
  (`private`, file-scope, no collision). **Fix:** use `TimerStateCase`.

### F64–F71 closure verdicts

**CLOSED:** F64 (disjunction correct, `isIdle` unique repo-wide, comment now true), F66 (function-name
citations verified exhaustive by grep — exactly three `setNoticePending` calls plus
`flushBeforeExit`'s own write), F67, F68 (torn-write safety confirmed via the single `context.save()`;
`reply(true)` on timeout is correct — `false` would abort the quit, the very defect F56 raised),
F69, F71.
**PARTIAL:** F65 (drain closes the common case, but a write chained during it re-opens the window —
F72), F70 (immortal task gone, replacement carries a lost-wakeup race — F75).

## Resolution

All 8 findings → **fix now** (Tech Lead, 2026-08-06). None deferred, none dismissed. F74 carries an
explicit re-verification requirement: the guard-deletion mutation must fail F16 + F54 again before
it is treated as closed.

## Gate

**CHANGES REQUESTED** — F72–F79 return to `implement`. Ship is blocked until F72, F73 and F74 are
green (AC-06b record loss, AC-02 sleep loss, and the defused AC-01/AC-07 regression net), with
F75–F79 in the same pass. Re-review the changed surface afterwards.
