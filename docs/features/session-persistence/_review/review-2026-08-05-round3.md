# Review (round 3) — session-persistence — 2026-08-05

**Verdict: CHANGES REQUESTED**

| | |
|---|---|
| Scope | `git diff 6d5870e..HEAD` on `sdd/session-persistence` — 35 commits, 51 files, +5179 / −65 |
| Reviewers | two clean-context `sdd:reviewer` passes (opus, effort high): stage-1 AC trace, stage-2 quality |
| Baseline read | `spec.md` §4/§5/§6/§6.1/§8, `sad.md`, `data-model.md`, `test-plan.md`, `tasks.json`, `adr/0001`–`0005`, `CONTEXT.md`, review records rounds 1 + 2, frozen `timer-core/contracts/public-api.md`, `reports/2026-08/ac-08-sandbox-container-evidence.md`, `Makefile`, `project.yml` |
| Findings | 11 (5 stage-1, 6 stage-2) — 11 fix now, 0 deferred, 0 dismissed |
| Gate | `make test` green (86 + 26 package, 129 app); `make vet` clean; 15 consecutive full-gate runs, 0 failures |

Round 2's twelve findings (F22–F33) are **all genuinely closed** — both reviewers agree, and both
independently re-derived the F22 predicate's exactness and re-confirmed the F25/F26 mutation results.
No test was disabled, skipped or weakened by R15–R18.

**F22's predicate was formally checked and is exact.** `reconcile` reaches `.idle` *only* via
`resetToIdle()` on `!isValid` (`TimerEngine.swift:227-230`); every valid branch lands
`.focus`/`.overtime`/`.breakRunning`/`.paused`/`.awaitingNext`, including AC-04's overtime-off expiry
(which also emits) and AC-09b's backward clock. So `wasIdle == false && state == .idle` ⟺ the
validity gate rejected the snapshot: no false positive, no false negative.

**Three findings are defects introduced by the round-2 fixes themselves** (F34, F35, F37), and two
more are bookkeeping errors in that round's own record and comments (F37, F38). The AC set still
traces end-to-end; what regressed is *coverage of the production wiring* and the honesty of two
comments.

## AC coverage

| AC | Code | Test | Verdict |
|---|---|---|---|
| AC-01 | `SessionPersistenceCoordinator.swift:184-211`; `PopoverView.swift:17-21` | `SessionPersistenceUnrestorableResetTests.swift:132-160`; `PopoverNoticeSeamTests.swift:55-130` | PARTIAL — F34, F35, F39 |
| AC-02 | `SessionPersistenceCoordinator.swift:241-279`; `AppLifecycleObserver.swift:12-22` | `SessionPersistenceWakeSafetyTests.swift:16-83`; `SessionPersistenceHistoryAndSleepTests.swift:54-108` | PARTIAL — F34 (production wake wiring unexercised) |
| AC-03 | `SessionStore.swift:43-64,140-174` | `SessionPersistenceHistoryRoundTripTests.swift:24-62,106-129` | PARTIAL — F36 (no on-disk reopen) |
| AC-04 | `SessionPersistenceCoordinator.swift:194-197` | `SessionPersistenceRestoreMatrixTests.swift:89-107` | SATISFIED |
| AC-05 | `SessionPersistenceCoordinator.swift:173-189,212-232` | `SessionPersistenceUnrestorableResetTests.swift:41-179` | PARTIAL — F34, F35 |
| AC-05b | `SessionStore.swift:66-79`; coordinator `:334-347` | `SessionStoreTests.swift:85-111`; `SessionPersistenceWriteFailureDeliveryTests.swift:179-195` | PARTIAL — F35 |
| AC-06 | `SessionStore.swift:43-64`; `StoredFocusSession.swift:8` | `SessionStoreTests.swift:316-330` | SATISFIED |
| AC-06b | `SessionStore.swift:57-63` | `SessionStoreTests.swift:285-314`; `SessionPersistenceRestoreMatrixTests.swift:187-214` | SATISFIED |
| AC-07 | `StoredLiveSnapshot.swift:5-10`; `SessionStore.swift:116-127` | `SessionStoreTests.swift:12-37`; `SessionPersistenceCancelExitTests.swift:41-71` | SATISFIED |
| AC-08 | `FocusBar.entitlements:5`; `FocusBarApp.swift:70-89` (prod passes `nil`) | evidence report `:53-101`; `CompositionDegradedStoreTests.swift:44-61` | PARTIAL — F40 |
| AC-09 | `SessionPersistenceCoordinator.swift:158` | `SessionPersistenceRestoreMatrixTests.swift:43-159` | SATISFIED |
| AC-09b | engine clamp, unmodified | `SessionPersistenceRestoreMatrixTests.swift:69-73` | SATISFIED |
| AC-10 | `SessionPersistenceCoordinator.swift:353-376`; `FocusBarApp.swift:139-141` | `SessionPersistenceWriteFailureTests.swift:10-103`; `CompositionDegradedStoreTests.swift:63-100` | PARTIAL — F34, F41 |

**Use-case trace — clean.** No §4 story and no §5 AC drops out of the chain. Contract fidelity holds:
ADR-0001, ADR-0002 (single `save()` at `SessionStore.swift:63`, guarded by real mid-write injection),
ADR-0003 (`FocusCore` imports no SwiftData), ADR-0004 (case-only comparator; coordinator is the sole
store caller), ADR-0005 (notices ride in the announcing commit and degrade to memory).
`makeStoreContainer(url:)` does **not** weaken AC-08 — production is the only caller and passes `nil`.

## Findings

### Stage 1 — fix now

- **[F34] The production launch wiring is now executed by nothing** —
  `App/FocusBar/FocusBarApp.swift:133`; AC-01, AC-02, AC-05, AC-05b, AC-10. R18's
  `guard !Self.isRunningUnitTests else { return }` short-circuits `:137-158`: store creation,
  `makePersistence`, the `AppLifecycleObserver` that is AC-02's **only** production wake wiring, the
  swap to the notice-aware `PopoverView` (the only production place a banner renders),
  `onWillShowPopover`, and the `restore()` task. No test constructs `AppDelegate`, so deleting any
  one of those lines leaves the full 129-test gate green; `applicationShouldTerminate` (`:163-170`)
  is likewise uncovered. Before R18 the path at least *ran* in the host. **Fix:** extract `:137-158`
  into `AppComposition.wirePersistence(controller:menuBar:store:isDurable:)` and assert it installs
  the notice-aware popover content, sets `onWillShowPopover`, builds the wake observer, and restores;
  the delegate keeps the guard plus one call.
- **[F35] The dismissal-removes-the-banner assertion compares a pure function to itself** —
  `App/FocusBarTests/PopoverNoticeSeamTests.swift:82-83`; AC-01, AC-05, AC-05b, AC-10.
  `renderedHeight(notice:)` (`:37-50`) builds a fresh controller/coordinator/store per call, so
  `afterDismiss = renderedHeight(notice: nil)` re-renders a popover that never had a notice —
  `#expect(afterDismiss == baseline)` is `f(nil) == f(nil)`, green even if `dismissNotice()` left the
  banner on screen. The comment at `:81` describes an assertion that does not exist.
  `noBannerWhenNothingPending` (`:98-101`) has the same shape. The rest of the F25 fix
  (`withBanner > baseline + 20`) is genuine and does bite — both reviewers re-confirmed the mutation
  result. **Fix:** host the *dismissed* coordinator, re-`layout()` the same host, and assert the
  height falls back to the baseline.
- **[F36] No test anywhere reopens a store file, so "durable at graceful quit" is proven only
  against a live in-memory container** — `App/FocusBarTests/SessionPersistenceHistoryRoundTripTests.swift:20-22`,
  used by `:25-62` and `:71-104`; AC-03, spec §6 "quit-then-relaunch integration test asserting the
  last transition survived". Every "relaunch" is a fresh `SessionController` + coordinator over the
  **same live `ModelContainer`** from `makeTestContainer()`, often the same `SessionStore` actor. No
  test builds a second container over an existing URL, so nothing asserts a byte ever reaches disk —
  the exact property `markStoreNotDurable` exists to warn about. **Fix:** build via
  `makeTestContainer(at: tmpURL)`, release the first container after `flushBeforeExit()`, and
  construct a second `ModelContainer` at the same URL for the relaunch half.
- **[F37] The deleted-on-the-wrong-hypothesis stress test is still in the tree, and asserts the
  negation of the shipped fix's premise** — `Packages/FocusData/Tests/FocusDataTests/ContainerCreationSafetyTests.swift:16-17,24-38`
  vs `Makefile:27-31`; n/a. The suite states it pins "building containers concurrently is **safe**";
  the Makefile states the opposite as the reason `--no-parallel` is load-bearing. `--no-parallel`
  serializes *cases*, not the 32-/16-way `withThrowingTaskGroup` fan-out inside these two, so the
  suite re-performs on every gate run the operation the Makefile declares unsafe — and cannot go red
  if someone deletes `--no-parallel`, which is the only regression it claims to guard. It also leaks
  16 on-disk stores per run (`:51-56`). Round 2's record (`review-2026-08-05-round2.md:222-224`)
  states this file was deleted; it was not — R18 committed it. **Fix:** delete the suite (verified,
  not assumed) and correct the round-2 record's claim.
- **[F38] A test comment credits the F29 fix to the lock that the code says did not fix it** —
  `Packages/FocusData/Tests/FocusDataTests/StorageBudgetTests.swift:10-12`; n/a. It reads "Container
  *creation* is serialized process-wide in `Builders.swift`; that, not this attribute, is what fixed
  the intermittent SIGSEGV", contradicting `Support/Builders.swift:22-27` ("**This lock is not what
  fixed F29** — measured at 2 crashed runs in 25") and `Makefile:33-35`. A maintainer reading only
  this file could drop `--no-parallel` believing the lock covers it. **Fix:** name `--no-parallel`.

### Stage 2 — fix now

- **[F39] "One handle to await at exit" is true only of transition writes** —
  `App/FocusBar/Session/SessionPersistenceCoordinator.swift:47-49` vs `:193-200`, `:268-272`, `:290`;
  AC-01, AC-05, spec §6. The comment claims every owed write links onto `pendingWrite`, but
  `restore()` and `realignAfterWake()` write directly, off-chain. So ⌘Q while a launch-restore's
  notice-carrying write is in flight returns without awaiting it — the `.restoreBanner` /
  `.unrestorableState` that ADR-0005 made atomic can still be lost at exit, the class of gap F17
  closed for the transition path. A wake write racing a just-started transition write also has
  unspecified completion order at the `SessionStore` actor. **Fix:** link both onto `pendingWrite` the
  way `attach`'s closure does, and correct the comment.
- **[F40] The AC-08 guard cannot detect a leak created during the same run** —
  `App/FocusBarTests/CompositionDegradedStoreTests.swift:49-56`; AC-08. It reads only
  `default.store`, but a freshly created SwiftData store keeps its schema in `default.store-wal`
  until checkpoint (normally at process close) — so a leak produced by the run under test leaves the
  main file effectively empty and the check reports clean, deferring detection to the next run. Test
  ordering can put the guard before the leaking case. The evidence report's `find -name '*.store'`
  (`reports/2026-08/ac-08-sandbox-container-evidence.md:85`) shares the blind spot while `:98-101`
  claims they are the same check. **Fix:** glob `default.store*` and fail on any of the three files
  carrying the entity names; widen the report's `find` to `-name '*.store*'`.
- **[F41] Persistence is disabled by a probe that can false-positive, with no user-visible signal** —
  `App/FocusBar/FocusBarApp.swift:121-124`; AC-01, AC-03, AC-07, AC-10. `NSClassFromString("XCTestCase") != nil`
  is a property of the loaded image, not the harness. If XCTest is ever present in a shipped process
  the app launches with no store, no coordinator, no restore and no exit flush — and cannot say so,
  because `markStoreNotDurable` and the AC-10 notice are themselves inside the skipped block.
  `XCTestConfigurationFilePath` is already always set by `xcodebuild test`, so the clause buys
  nothing. **Fix:** drop the `NSClassFromString` disjunct.
- **[F42] `.DS_Store` and `.claude/settings.json` were committed by the AC-08 fix** — repo root, added
  by `9b196e2`; `.gitignore` has no `.DS_Store` rule; n/a. A 6 KB Finder binary is now tracked and
  will churn, and a tool permission allow-list landed inside a persistence commit. **Fix:**
  `git rm --cached` both, add `.DS_Store` to `.gitignore`.
- **[F43] Script damage from the twelve-call-site rewrite** —
  `App/FocusBarTests/CompositionDegradedStoreTests.swift:65,87`, `RestoreLatencyTests.swift:20`,
  `SessionPersistenceCancelExitTests.swift:43`; n/a. Four substituted lines carry 16 spaces of
  indentation inside an 8-space body. Semantics are clean — both reviewers checked all twelve sites
  for in-memory vs on-disk and migration-plan preservation — but the rewrite left `import SwiftData`
  unused in three files and reduced `SessionPersistenceHistoryRoundTripTests.swift:20-22` to a
  wrapper that only forwards. **Fix:** re-indent, drop the imports, inline the wrapper.
- **[F44] `waitUntilLoadBegins()` turns a future regression into a hung gate** —
  `App/FocusBarTests/SessionPersistenceLifecycleRaceTests.swift:35-38`, used at `:94`; AC-01. The
  continuation is resumed only from `loadLiveSnapshot()`. Correct today, but if `restore()` ever
  gains an early-out before the read, the awaiting test suspends forever — Swift Testing applies no
  default time limit, so the gate hangs rather than reporting. **Fix:** add `.timeLimit` to the
  suite, or resume waiters from a `defer` so a skipped read still unblocks.

### Round-2 closure verdicts

All twelve **CLOSED**. F22 (predicate proven exact against the engine), F23 (`queueNotice` on both
branches, both throw-flags set in test), F24 (read hoisted; counter and anchor untouched; no
legitimate write failure stopped being counted), F25 (mutation-verified; one residual → F35), F26
(mutation-verified; one residual → F36), F27 (production passes `nil`; hosted-bundle diagnosis
confirmed via `project.yml:38-52`), F28, F29 (mechanically in effect; residuals → F37, F38), F30,
F31, F32, F33.

### Checked and clean

`makeStoreContainer`'s production behaviour is byte-identical for `url: nil` (the `if let … else`
expression compiles to the same single call). `--no-parallel` reaches both packages via the `PKGS`
foreach. No test disabled, skipped or weakened by R15–R18. Module direction holds. No
`print`/`NSLog`/`os_log` in shipped sources; titles reach the UI only as SwiftUI `Text` and are never
interpolated into notice copy. Entitlements unchanged. The §8-deferred F18–F20 remain deferred by
decision.

## Resolution

All 11 findings → **fix now** (Tech Lead, 2026-08-05). None deferred, none dismissed.

## Gate

**CHANGES REQUESTED** — F34–F44 return to `implement`. Ship is blocked until F34–F38 (stage 1) and
F39–F41 are green, with F42–F44 in the same pass. Re-review the changed surface afterwards.
