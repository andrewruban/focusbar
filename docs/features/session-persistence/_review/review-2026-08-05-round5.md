# Review (round 5) — session-persistence — 2026-08-05

**Verdict: CHANGES REQUESTED**

| | |
|---|---|
| Scope | `git diff 14e4984..HEAD` on `sdd/session-persistence` — 42 commits, 51 files, +6003 / −65 |
| Reviewers | two clean-context `sdd:reviewer` passes (opus, effort high): stage-1 AC trace, stage-2 quality |
| Baseline read | `spec.md`, `sad.md`, `data-model.md`, `test-plan.md`, `tasks.json`, `adr/0001`–`0005`, `CONTEXT.md`, review records rounds 1–4, `timer-core/contracts/public-api.md`, AC-08 evidence, `Makefile`, `project.yml` |
| Findings | 10 (3 stage-1, 7 stage-2) — 10 fix now, 0 deferred, 0 dismissed |
| Gate | `make test` green (86 + 24 package, 135 app); `make vet` clean; 10 consecutive full-gate runs, 0 failures |

Round 4's nine findings (F45–F53) are **all closed**. `hasCompletedRestore` was independently
traced through every reachable state by both reviewers — nil `controller`, `restore()` throwing,
wake before restore, fresh install then ⌘Q, `markStoreNotDurable` — and **no production path skips a
flush that spec §6 requires**. F46's chained reset write has no retain cycle and writes a fresher,
not staler, payload. F48's `do`-block release, F49's `.mappedIfSafe` + `try?`, and F53's
strengthened `completedWrites >= 2` all verified as genuine.

**R22–R24 introduced four regressions** (F55, F56, F58, F59) — after round 4 introduced none. Three
of them reintroduce patterns earlier rounds spent passes removing: an untested lifecycle hook
(F34/F47's shape), a sleep-and-hope test (F31/F53's shape), and a comment that overclaims (the
fourth consecutive round). The trend by count is 21 → 12 → 11 → 9 → 10; by *fix-introduced* defects
it is 3 → 3 → 0 → 4.

**F54 is pre-existing and was missed by all five rounds** — a second ghost-session path in the same
launch-read window as F16 and F45.

## AC coverage

| AC | Code | Test | Verdict |
|---|---|---|---|
| AC-01 | `SessionPersistenceCoordinator.swift:198-264`; `FocusBarApp.swift:62-119` | `CompositionPersistenceTests.swift:50-166`; `PopoverNoticeSeamTests.swift:63-100` | PARTIAL — F55 |
| AC-02 | `:301-343`; `AppLifecycleObserver.swift:24-31` | `SessionPersistenceCoordinatorTests.swift:359-386`; `CompositionPersistenceTests.swift:84-94` | SATISFIED |
| AC-03 | `SessionStore.swift:43-64,148-175` | `SessionPersistenceHistoryRoundTripTests.swift:34-118` (real on-disk reopen) | SATISFIED |
| AC-04 | `:208,223-239` | `SessionPersistenceRestoreMatrixTests.swift:89-107` | SATISFIED |
| AC-05 | `:265-292`; `SessionStore.swift:23-34` | `SessionPersistenceUnrestorableResetTests.swift:41-179`; `SessionPersistenceLifecycleRaceTests.swift:242-268` | SATISFIED |
| AC-05b | `:411-424`; `SessionStore.swift:66-79` | `SessionPersistenceCoordinatorTests.swift:288-310` | SATISFIED |
| AC-06 | `SessionStore.swift:43-64`; `StoredFocusSession.swift:8` | `SessionPersistenceRestoreMatrixTests.swift:217-227` | SATISFIED |
| AC-06b | `SessionStore.swift:57-63` | `SessionPersistenceRestoreMatrixTests.swift:187-214` | SATISFIED |
| AC-07 | `StoredLiveSnapshot.swift:5-10,16`; `SessionStore.swift:116-127` | `SessionPersistenceCancelExitTests.swift:12-42` | **PARTIAL — F54** |
| AC-08 | `FocusBar.entitlements:5`; `FocusBarApp.swift:146-165` | evidence report `:60-114`; `CompositionDegradedStoreTests.swift:44-76` | SATISFIED |
| AC-09 | `:207-209` | `SessionPersistenceRestoreMatrixTests.swift:43-159` | SATISFIED |
| AC-09b | engine clamp, unmodified | `SessionPersistenceRestoreMatrixTests.swift:69-73` | SATISFIED |
| AC-10 | `:426-434,443-453` | `SessionPersistenceWriteFailureTests.swift`; `CompositionDegradedStoreTests.swift:78-117` | SATISFIED |

**All eight §6 NFRs are measured.** Use-case trace clean: every §4 story reaches ≥1 AC, a §6 flow,
code and a real test. US-01 carries F55's gap; US-05 carries F54's.

**Contract fidelity holds** — ADR-0001 through ADR-0005, `data-model.md` field-for-field, and the
frozen `timer-core` API consumed read-only (`snapshot()` / `reconcile(_:)` / `currentSchemaVersion`).

## Findings

### Stage 1 — fix now

- **[F54] A cancel during the launch read resurrects the cancelled session** —
  `App/FocusBar/Session/SessionPersistenceCoordinator.swift:192-196`; AC-07, AC-01. The F16 guard
  uses `if case .idle = controller.state` as its proxy for "no live input yet". A start-then-cancel
  inside the read window (spec §6 budgets it at up to 500 ms) returns the engine to `.idle`, so the
  guard does **not** fire; `restore()` then reconciles the snapshot read *before* the cancel,
  applies it, writes it back (`:241-253`) and queues `.restoreBanner`. The Engineer's explicit
  cancellation is reversed and a stale session returns — the ghost AC-07 exists to forbid ("a
  cancelled or idle state is itself persisted so a stale earlier session cannot come back"). The
  cancel's own idle write landed correctly; the stale in-memory read overwrites it. Pre-existing,
  same window and class as F16/F45, missed by all five rounds; no test covers it. **Fix:** a
  `hasSeenLiveInput` flag set in `attach`'s `onStateChange` closure (`:119-139`, before the
  `isTransition` early-out); guard on `hasSeenLiveInput || !isIdle`. Cover with a
  `DelayedSessionStoring(loadDelay:)` case that starts and cancels between `waitUntilLoadBegins()`
  and `restoring.value`, asserting the state stays `.idle` and no non-idle snapshot is written.
- **[F55] F45's guard 1 is production code no test constrains** — `App/FocusBar/FocusBarApp.swift:114`
  against `App/FocusBarTests/CompositionPersistenceTests.swift:143-165`; AC-01, spec §6. Deleting
  `await restored?.value` leaves all 135 app tests green — **confirmed by mutation**. The
  `#expect(replyCount == 0)` at `:151` sits before the first `await`, so on `@MainActor` the spawned
  Task provably has not started and the expectation is true either way; every later assertion is
  satisfied by guard 2 alone, because with guard 1 gone `flushBeforeExit()` returns without writing
  and `idleWrites.isEmpty` holds *because* nothing was written. This is the F34/F47 shape — a
  mutation-surviving lifecycle hook — reintroduced by the fix for F47. R22's message disclosed it as
  "not independently provable"; that disclosure was honest but **wrong**: both reviewers
  independently showed the ordering is observable. **Fix:** capture the store's write state (or
  `controller.state`) inside the `reply` closure and assert the restore's write had already landed
  when the reply fired.
- **[F56] R22 made a stuck store read able to block quit forever** —
  `App/FocusBar/FocusBarApp.swift:113-118`; spec §6 vs §3. `terminate` returns `.terminateLater` and
  replies only after `await restored?.value` → `await coordinator.flushBeforeExit()`, neither
  bounded. If SwiftData blocks on the container (locked or stalled volume, damaged container
  directory), `NSApp.reply(toApplicationShouldTerminate:)` is never called: the app cannot be quit
  and macOS reports "FocusBar cancelled logout" at shutdown. Before R22 a ⌘Q during the read replied
  immediately — that was F45's bug, but it bounded the quit. The only behavioural exposure R22–R24
  added. **Fix:** race `restored` against a timeout and, on expiry, proceed to `flushBeforeExit()`
  anyway — guard 2 already refuses to clobber in that state, so the worst case is a skipped final
  write rather than an unquittable app.

### Stage 2 — fix now

- **[F57] The `pendingWrite` comment R23 rewrote *to stop overclaiming* is still wrong in three
  ways** — `App/FocusBar/Session/SessionPersistenceCoordinator.swift:47-63`. (a) It says "the
  **four** bare `setNoticePending` calls" and names three functions; there are exactly three sites —
  `:405`, `:415`, `:445` (verified by grep). The R23 commit body repeats the miscount. (b) "Every
  write that advances the live snapshot links onto it" omits `flushBeforeExit`'s own
  `store.saveLiveSnapshot` at `:364`, an unlisted fifth off-chain site that does advance the
  snapshot. (c) The "a lost one degrades to `undurableNotices`" rationale is false for
  `dismissNotice`'s clear at `:405` — a lost clear degrades to nothing and re-shows the banner,
  which is what the comment at `:392-401`, added in the *same* round, says in the opposite
  direction. F39, F46 and F50 were all comment-truth findings on this same block. **Fix:** three,
  not four, with the sites named; list `flushBeforeExit`'s write as the site that *is* the drain and
  cannot link onto itself; exclude `dismissNotice` from the degradation rationale.
- **[F58] The new terminate test is sequenced by a bare 280 ms sleep, in a suite with no
  `.timeLimit`** — `App/FocusBarTests/CompositionPersistenceTests.swift:154` with `:129-131`; AC-01.
  100 ms read + 100 ms write + the flush's own write leaves ~80 ms of margin before
  `#expect(replyCount == 1)`; on a loaded host the gate reddens spuriously. This is the sleep-and-hope
  shape F31 (round 2) and F53 (round 4) removed elsewhere, and `DelayedSessionStoring` already
  carries the handshakes that make it unnecessary. **Fix:** have `reply` resume a
  `CheckedContinuation` and await it; add `.timeLimit(.minutes(1))` to the suite.
- **[F59] R24's F51 fix missed the observer R22 had just added** —
  `App/FocusBarTests/CompositionPersistenceTests.swift:137-139` against the sibling at `:63-70`.
  No `notificationCenter:` argument means this `AppLifecycleObserver` registers on
  `NSWorkspace.shared.notificationCenter` and stays registered for the whole case, so F51's
  invariant ("no test observer lives on the global channel") is not actually established. **Fix:**
  pass a private `NotificationCenter()` here too.
- **[F60] `hasCompletedRestore`'s doc claims "by any path", but one return path does not set it** —
  `App/FocusBar/Session/SessionPersistenceCoordinator.swift:87-88` against `:177-178`. The `defer`
  sits after `guard let controller else { return }`, so a `restore()` on a coordinator whose weak
  controller has gone leaves the flag `false` forever. Behaviourally harmless (`flushBeforeExit`
  guards on the same weak reference at `:351`), but it is the fourth round running that a comment
  states more than the code does. **Fix:** scope the claim to paths that reach the `defer`.
- **[F61] `DelayedSessionStoring`'s record path is asymmetric with its snapshot path** —
  `App/FocusBarTests/SessionPersistenceLifecycleRaceTests.swift:96-105` against `:87-95`.
  `recordCompletedFocus` never calls `signalWriteBegan()`, so `waitUntilWriteBegins()` suspends
  forever if the first write under test is a record write — burning the suite's 1-minute limit and
  reporting a timeout instead of the real failure. It also discards `advancingTo:` and
  `markingPending:`, so an assertion about a notice riding a completed-focus write would fail for
  the wrong reason. R24 made this the bundle's single store double, so the trap is one test away.
  **Fix:** signal and record exactly as `saveLiveSnapshot` does.
- **[F62] Two divergent app-layer snapshot builders, with different `schemaVersion` defaults** —
  `App/FocusBarTests/SessionPersistenceWakeSafetyTests.swift:86-91` (defaults to
  `TimerEngine.currentSchemaVersion`) vs `App/FocusBarTests/SessionPersistenceCoordinatorTests.swift:151-155`
  (hardcodes `schemaVersion: 1`); AC-05. Both are file-scope and used across suites. They agree only
  because `TimerEngine.currentSchemaVersion == 1`; the day it becomes 2, every `makeSnapshot` case
  silently crosses into AC-05's version-mismatch branch. **Fix:** one builder in
  `App/FocusBarTests/Support/`, defaulting to `TimerEngine.currentSchemaVersion`, with
  version-mismatch cases passing the literal explicitly.
- **[F63] spec §8's deferred item now misdescribes the code R22 moved** —
  `docs/features/session-persistence/spec.md:311-314`. The F20 bullet says launch/terminate "shipped
  inline in `AppDelegate`", but both now live in `AppComposition` (`FocusBarApp.swift:62` and
  `:107`) — and where they live is the open question's whole premise. Not re-raising F20's deferral,
  only the record no longer matching the tree. **Fix:** restate against the current tree.

### Round-4 closure verdicts

All nine **CLOSED**: F45 (guard 2 mutation-proven and correct in every enumerated state; guard 1
unproven → F55), F46, F47, F48, F49, F50, F51 (residual → F59), F52 (the "not mutation-provable"
disclosure is **warranted** here — Debug keeps locals to end of scope; it is a correctness guarantee
under optimisation, not dead code), F53 (assertion correct, not over-fitted).

### Checked and clean

`chainedThrowing` holds all invariants with the new AC-05 caller — no retain cycle, no stale
payload, no deadlock, per-call error boxes. `terminate` cannot deadlock (returns `.terminateLater`
synchronously, releasing the main actor before the Task runs) and its `.terminateNow`-with-nil-
coordinator path is correct. `nonisolated(unsafe)` on `notificationCenter` is required, not
gratuitous. `saveLiveSnapshot(markingPending: nil)` preserves notice flags. No test was disabled,
skipped, weakened, or given a `withKnownIssue`. Module boundaries and repo hygiene clean; §6.1
privacy unchanged by R22–R24.

## Resolution

All 10 findings → **fix now** (Tech Lead, 2026-08-05). None deferred, none dismissed.

## Gate

**CHANGES REQUESTED** — F54–F63 return to `implement`. Ship is blocked until F54 (the AC-07 ghost),
F55 and F56 are green, with F57–F63 in the same pass. Re-review the changed surface afterwards.
