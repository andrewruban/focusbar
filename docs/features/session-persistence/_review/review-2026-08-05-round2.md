# Review (round 2) — session-persistence — 2026-08-05

**Verdict: CHANGES REQUESTED**

| | |
|---|---|
| Scope | `git diff 14e4984..HEAD` on `sdd/session-persistence` — 28 commits, 46 files, +4394 / −65 |
| Reviewers | two clean-context `sdd:reviewer` passes (opus, effort high): stage-1 AC trace, stage-2 quality |
| Baseline read | `spec.md` §4/§5/§6/§6.1/§8, `sad.md` §5/§6/§7/§8/§10/§11, `data-model.md`, `test-plan.md`, `tasks.json`, `adr/0001`–`0005`, `CONTEXT.md`, `_review/review-2026-08-05.md`, frozen `timer-core/contracts/public-api.md`, `reports/2026-08/ac-08-sandbox-container-evidence.md` |
| Findings | 12 (5 stage-1, 7 stage-2) — 12 fix now, 0 deferred, 0 dismissed |
| Gate | `make test` green (packages + app bundle) — **except a non-deterministic SIGSEGV**, see F29 |

This is the **re-review** of round 1 (`review-2026-08-05.md`, CHANGES REQUESTED, 21 findings).
F01–F17 were fixed in commits R0–R14; F18–F21 were deferred to spec §8.

**Round-1 closure: 15 of 17 genuinely closed.** F01–F12 and F15–F17 are closed by real fixes with
assertions that bite — mentally mutating the production behaviour breaks them. No test was disabled,
skipped, or weakened by R0–R14; R10 replaced the staged-context "crash" blocks with genuine in-write
injection rather than deleting coverage. **F13 and F14 are only half closed** (→ F25, F26), and the
R-commits introduced **three new stage-1 defects** (F22, F23, F24).

## AC coverage

| AC | Code | Test | Verdict |
|---|---|---|---|
| AC-01 | `SessionPersistenceCoordinator.swift:173-194`; `PopoverView.swift:17-21` | `SessionPersistenceAtomicNoticeTests.swift:36-70`; `SessionPersistenceCoordinatorTests.swift:187-212` | PARTIAL — F22, F23, F25, F26 |
| AC-02 | `SessionPersistenceCoordinator.swift:229-252`; `AppLifecycleObserver.swift:14-21` | `SessionPersistenceHistoryAndSleepTests.swift:57-111`; `SessionPersistenceWakeSafetyTests.swift:16-63` | PARTIAL — F24 |
| AC-03 | `SessionStore.swift:43-64,154-174` | `SessionPersistenceHistoryRoundTripTests.swift:29-92` | SATISFIED |
| AC-04 | `SessionPersistenceCoordinator.swift:181-194` | `SessionPersistenceRestoreMatrixTests.swift:93-114` | SATISFIED |
| AC-05 | `SessionPersistenceCoordinator.swift:203-219`; `SessionStore.swift:23-34` | `SessionPersistenceUnrestorableResetTests.swift:46-104`; `SessionPersistenceHistoryAndSleepTests.swift:25-52` | PARTIAL — F22, F23, F25, F32 |
| AC-05b | `SessionStore.swift:66-79`; `SessionPersistenceCoordinator.swift:307-320` | `SessionStoreTests.swift:85-111`; `SessionPersistenceWriteFailureDeliveryTests.swift:67-83` | PARTIAL — F25 |
| AC-06 | `SessionStore.swift:43-64` (one `save()`) | `SessionStoreTests.swift:285-330`; `SessionPersistenceHistoryAndSleepTests.swift:85-111` | SATISFIED |
| AC-06b | `SessionStore.swift:57-63` | `SessionStoreTests.swift:285-301`; `SessionPersistenceRestoreMatrixTests.swift:197-224` | SATISFIED |
| AC-07 | `StoredLiveSnapshot.swift:5-10`; `SessionStore.swift:116-127` | `SessionStoreTests.swift:12-37`; `SessionPersistenceCancelExitTests.swift:41-76` | SATISFIED |
| AC-08 | `FocusBar.entitlements:5`; `project.yml:41` | `reports/2026-08/ac-08-sandbox-container-evidence.md:39-61` | **PARTIAL — F27, F28** |
| AC-09 | `SessionPersistenceCoordinator.swift:181`; `SessionController.swift:97-101` | `SessionPersistenceRestoreMatrixTests.swift:47-166` | SATISFIED |
| AC-09b | engine clamp, unmodified by the app | `SessionPersistenceRestoreMatrixTests.swift:73-77`; `SessionPersistenceCoordinatorTests.swift:337-357` | SATISFIED |
| AC-10 | `SessionPersistenceCoordinator.swift:326-349,277-280`; `FocusBarApp.swift:63-73` | `SessionPersistenceWriteFailureDeliveryTests.swift:23-65`; `CompositionDegradedStoreTests.swift:25-50` | PARTIAL — F23, F24 |

**Use-case trace — clean.** Every §4 story reaches ≥1 AC, a §6 flow, code and a real test:
US-01→AC-01/04/09 (flows 1,2); US-02→AC-03/06b (flow 2); US-03→AC-02/09b (flow 3);
US-04→AC-05/10 (flows 1,6); US-05→AC-05b/06/07 (flows 1,2,4,5); US-06→AC-08 (flow-exempt per
`sad.md` §6). No user story or AC dropped out of the chain.

**Contract fidelity — holds.** ADR-0001 (entitlement, no network/file-access keys), ADR-0002 (one
`save()` at `SessionStore.swift:63`, now guarded by real mid-write injection), ADR-0003 (`FocusCore`
imports no SwiftData; the adapter is injected only at `FocusBarApp.swift:104-107`), ADR-0004 (the
coordinator is the sole store caller, case-only comparator at `:359-372`) and ADR-0005 (the notice
rides in the announcing commit) are all honoured — ADR-0005's violation (round-1 F07) is closed.
`data-model.md` matches the shipped `@Model` types field for field. The frozen `timer-core` API is
consumed read-only and `reconcile`'s result is applied verbatim.

## Findings

### Stage 1 — fix now

- **[F22] A decodable-but-engine-invalid snapshot is announced as a resumed session** —
  `App/FocusBar/Session/SessionPersistenceCoordinator.swift:163-178`; AC-05, AC-01. Restore judges
  "unrestorable" **only** by `snapshot.schemaVersion`, but the engine's validity gate
  (`Transitions.swift:104-125`) also rejects a negative `longBreakTally` or any negative duration.
  Such a snapshot decodes, passes the version check, `reconcile` resets the engine to `.idle`, and
  the coordinator still queues `.restoreBanner` — the Engineer is told "Resumed your focus session."
  for a session that was discarded. That is the inverse of AC-05's "couldn't be restored and was
  reset" and of `CONTEXT.md`'s definition (a snapshot that **fails the engine's validity gate**).
  The comment at `:163-166` grants this exemption; the spec does not. No test covers it
  (`SessionPersistenceCoordinatorTests.swift:273-286` covers the version branch only).
  **Fix:** derive `noticeOwed` *after* `controller.reconcile(snapshot)` — if the snapshot's state
  was non-idle and the engine landed on `.idle` with no emitted record, queue `.unrestorableState`.
  The write at `:187-194` still carries it, so ADR-0005 atomicity is preserved.
- **[F23] A notice whose carrying write fails is dropped entirely, not degraded to memory** —
  `App/FocusBar/Session/SessionPersistenceCoordinator.swift:201` and `:218`; AC-01, AC-05. Both
  post-failure fallbacks are a bare `try? await store.setNoticePending(...)` — neither touches
  `undurableNotices` / `pendingNotice`. On an unwritable volume an unreadable snapshot resets the
  session and the Engineer is told **nothing**, and a restored session's banner is lost, breaking
  AC-01's "never discarded unseen". This is precisely the defect the F03 fix installed
  `queueNotice(_:)` (`:339`) to prevent — applied only to `.writeFailure`. No test combines
  `setShouldThrowOnWrite(true)` + `setShouldThrowOnNoticeWrite(true)` with a corrupt or restorable
  snapshot. **Fix:** replace both calls with `await queueNotice(noticeOwed)` /
  `await queueNotice(.unrestorableState)`.
- **[F24] A snapshot *read* failure at wake counts as a write failure and poisons every later wake**
  — `App/FocusBar/Session/SessionPersistenceCoordinator.swift:229-251` with `:130`; AC-02, AC-10.
  The `do` block wraps both `freshestSnapshotForWake()` (a read) and the write, so a thrown
  `loadLiveSnapshot()` reaches `recordWriteFailure()` at `:250` — two corrupt-snapshot wakes show
  "this session currently can't be saved" while writes are healthy. That is the exact conflation
  round-1 F08 fixed for `checkHistoryForDamage()`, reintroduced on the wake path. R5 made it worse
  than a wrong message: `freshestSnapshotForWake` now branches on `consecutiveFailures > 0`, so a
  read-only failure **permanently** switches wake to the in-memory anchor and ignores a healthy
  stored row thereafter. `SessionPersistenceWakeSafetyTests.swift:65-83` exercises the path and
  never checks the counter. **Fix:** hoist the read out of the `do`; on read failure return without
  touching `consecutiveFailures`.
- **[F25] F13 is half closed — the popover render assertion is a tautology** —
  `App/FocusBarTests/PopoverNoticeSeamTests.swift:38` vs `:61`; AC-01, AC-05, AC-05b, AC-10. With a
  notice pending the test asserts `host.fittingSize.height > 0`; the no-banner test at `:61` asserts
  the *identical* predicate. Deleting the `if let persistence, let notice` branch at
  `PopoverView.swift:17-21` leaves the whole suite green — the regression F13 exists to catch. The
  copy is checked by calling `NoticeBannerView.text(for:)` directly (`:41`), never through the view
  tree, so the one UI-observable outcome all four notice ACs promise is still unguarded at the
  component level `test-plan.md:21` requires. (The hook half — `onWillShowPopover` — *is* closed at
  `:67-90`.) **Fix:** measure the no-banner height as a baseline and assert the with-banner render
  is strictly taller, or walk the hosted view's subview tree for the banner text.
- **[F26] F14 is half closed — "durability at graceful quit" is still unmeasured** —
  `App/FocusBar/Session/SessionPersistenceCoordinator.swift:259-272` with
  `App/FocusBarTests/SessionPersistenceCancelExitTests.swift:88-91`; AC-01, spec §6 row
  "quit-then-relaunch integration test asserting the last transition survived". The exit-flush tests
  assert only that the call *awaits* (`writeCompleted`, `recordedSessions.count == 1`); nothing
  reads the written snapshot back, so replacing `controller.snapshot()` at `:265` with any other
  value (an idle snapshot, say) leaves every test green. R13 measured the other three §6 rows but
  not this one. **Fix:** extend `SessionPersistenceHistoryRoundTripTests` — run a focus,
  `flushBeforeExit()`, then relaunch a fresh controller + coordinator over the same real store and
  assert the restored `TimerState` matches the pre-quit state.

### Stage 2 — fix now

- **[F27] The test bundle writes a real session store outside any sandbox container** —
  `App/FocusBarTests/CompositionDegradedStoreTests.swift:20`; AC-08, spec §6.1. The test calls the
  **production** `AppComposition.makeStoreContainer()`, which resolves SwiftData's *default* URL; in
  the unsandboxed test host that is `~/Library/Application Support/default.store`. Verified present
  on this machine during the review: 86 KB store + `-shm`/`-wal`, mtime 2026-08-05 16:42, and
  `sqlite3 .tables` lists `ZSTOREDFOCUSSESSION` / `ZSTOREDLIVESNAPSHOT`. So `make test` writes
  FocusBar session data to a user-visible location on every run, and shares a store path with any
  other app using SwiftData defaults — the "never written to a shared or user-visible location"
  clause of AC-08. **Fix:** make the `ModelConfiguration` a parameter of `makeStoreContainer` and
  inject a temp URL in the test; delete the stray store.
- **[F28] The AC-08 evidence uses a check that cannot detect the leak it rules out** —
  `reports/2026-08/ac-08-sandbox-container-evidence.md:59-60`; AC-08. The recorded proof is
  `find ~/Library/Application\ Support -iname '*focusbar*' -maxdepth 2` → "(no results)". SwiftData's
  default file is named `default.store`, never `*focusbar*` — the file was there when the evidence
  was recorded and the check reported clean. R14's evidence is unsound for exactly the failure mode
  it claims to exclude. **Fix:** re-run by content (`-name 'default.store*'` plus a `sqlite3 .tables`
  check for the FocusBar entities) and re-record.
- **[F29] The gate is non-deterministic — concurrent `ModelContainer` creation SIGSEGVs** —
  `Packages/FocusData/Tests/FocusDataTests/Support/Builders.swift:9` and
  `Packages/FocusData/Tests/FocusDataTests/StorageBudgetTests.swift:11`; n/a. ~20 tests across 4
  suites each build their own container concurrently. Measured: 1 crash in 7 `make test` runs
  (reviewer: 3 in 8 parallel runs vs **0 in 10 `--no-parallel` runs**). The crash report faults at
  `EXC_BAD_ACCESS 0x0` inside
  `-[NSPersistentStoreCoordinator addPersistentStoreWithType:…] → createTablesForEntities: →
  _generateTriggerSQL`, i.e. during store creation *before* tests finish — the run aborts; this is
  not benign post-pass teardown. `.serialized` on `StorageBudgetTests` orders only that suite. The
  same pattern exists in the app bundle (`SessionPersistenceRestoreMatrixTests.swift:20`,
  `SessionPersistenceHistoryAndSleepTests.swift:14`, `SessionPersistenceUnrestorableResetTests.swift:19`,
  `SessionPersistenceCancelExitTests.swift:44`, `CompositionPersistenceTests.swift:18`).
  **Fix:** serialize container creation (one shared lazily-built container behind a lock, or
  `.serialized` on every suite that creates one); then restore the temp-directory cleanup
  `StorageBudgetTests.swift:29-31` removed on the wrong diagnosis — it currently leaks ~1 MB of
  sqlite per run.
- **[F30] `handleStateChange(_:emitting:)` is dead and bypasses the serialization F17 introduced** —
  `App/FocusBar/Session/SessionPersistenceCoordinator.swift:96-102`; n/a. Grep across `App/` and both
  packages finds no caller (confirmed). It duplicates the transition detection and `lastCase`
  mutation that now live in the `attach` closure at `:75-78`, but writes directly via
  `performTransitionWrite` without linking onto `pendingWrite` — any future caller silently reopens
  the exit-durability race F17 closed. **Fix:** delete it; the closure is the only entry point.
- **[F31] The F16 race test can pass without entering the race** —
  `App/FocusBarTests/SessionPersistenceLifecycleRaceTests.swift:70`; AC-01. It relies on a wall-clock
  `Task.sleep(30 ms)` landing inside the store double's `loadDelay: 120 ms`. If the host stalls and
  `restore()` finishes first, `controller.start` runs afterwards and `case .focus` passes vacuously —
  the guard at `SessionPersistenceCoordinator.swift:153` never exercised. **Fix:** have
  `DelayedSessionStoring` signal (continuation or flag) that `loadLiveSnapshot` has begun and act on
  that signal; additionally assert the stored idle snapshot was *not* reconciled.
- **[F32] The "reset is real on disk" test asserts nothing when the reload is nil** —
  `App/FocusBarTests/SessionPersistenceUnrestorableResetTests.swift:79-83`; AC-05. `if let reloaded { … }`
  passes silently when `loadLiveSnapshot()` returns nil — which is exactly what happens if the reset
  ever degrades to a notice-only row (`StoredLiveSnapshot.carriesSnapshot`, `StoredLiveSnapshot.swift:52`),
  the one outcome the test exists to rule out. **Fix:** `let reloaded = try #require(await store.loadLiveSnapshot())`.
- **[F33] spec §8 still carries the F21 debt item, which R8 already fixed** —
  `docs/features/session-persistence/spec.md:313-316`; n/a. The entry states "the early-out is decided
  asynchronously", but `SessionPersistenceCoordinator.swift:75-78` now decides
  `isTransition || session != nil` synchronously in the `onStateChange` closure and allocates no
  `Task` on a no-op tick (confirmed). It is a standing open TODO for work already done.
  **Fix:** strike the item, or restate the residual (one `Task` per real transition — by design).

### Round-1 closure verdicts

| Finding | Verdict | Evidence |
|---|---|---|
| F01 title → record loss | CLOSED | `FocusPickerView.swift:43-49` + `SessionStore.swift:163-166`; `FocusTitleBoundTests.swift:14-56` |
| F02 in-memory fallback silent | CLOSED | `FocusBarApp.swift:45-73`, coordinator `:277-280`; `CompositionDegradedStoreTests.swift:25-50` |
| F03 AC-10 notice undeliverable | CLOSED | coordinator `:326-349`; `SessionPersistenceWriteFailureDeliveryTests.swift:23-65` |
| F04 unrestorable row never reset | CLOSED | coordinator `:213-215`; `SessionPersistenceUnrestorableResetTests.swift:46-66,87-104` |
| F05 notice-only row read as corrupt | CLOSED | `StoredLiveSnapshot.swift:52-57`, `SessionStore.swift:26-28,83-89`; `SessionStoreTests.swift:227-256` |
| F06 wake clobbers live session | CLOSED | coordinator `:129-134`; `SessionPersistenceWakeSafetyTests.swift:16-41` |
| F07 banner in a second transaction | CLOSED | `SessionStoring.swift:22-31`, `SessionStore.swift:36-64`, coordinator `:187-194`; `SessionPersistenceAtomicNoticeTests.swift:36-55` |
| F08 read failure counted as write failure | CLOSED for history — **reintroduced at wake (F24)** | coordinator `:313-319`; `SessionPersistenceWriteFailureDeliveryTests.swift:67-83` |
| F09 AC-03 untested | CLOSED | `SessionPersistenceHistoryRoundTripTests.swift:29-92` |
| F10 tautological atomicity tests | CLOSED | `SessionStoreTests.swift:281-314`; `SessionPersistenceRestoreMatrixTests.swift:193-224` |
| F11 AC-05 history clause vacuous | CLOSED | `SessionPersistenceHistoryAndSleepTests.swift:25-52` |
| F12 AC-02 "finished while asleep" untested | CLOSED | `SessionPersistenceHistoryAndSleepTests.swift:57-111` |
| F13 popover delivery seam | **PARTIAL → F25** | hook closed (`PopoverNoticeSeamTests.swift:67-90`); render tautological (`:38`) |
| F14 unmeasured §6 budgets | **PARTIAL → F26** | closed: `RestoreLatencyTests.swift:15-53`, `StorageBudgetTests.swift:53-95`, `SessionStoreTests.swift:163-177`; open: graceful-quit read-back |
| F15 AC-08 evidence absent | **PARTIAL → F28** | report exists but its check is unsound |
| F16 restore races user input | CLOSED (test weak → F31) | coordinator `:153-157`; `SessionPersistenceLifecycleRaceTests.swift:59-81` |
| F17 exit flush misses in-flight record | CLOSED | serialized chain coordinator `:84-89` + `await pendingWrite?.value` `:263`; `SessionPersistenceLifecycleRaceTests.swift:86-109` |

### Checked and clean

No test disabled, skipped, or weakened by R0–R14. Module direction holds (`FocusCore` owns the port
and imports no SwiftData; `FocusData` depends only on `FocusCore`). No `print`/`NSLog`/`os_log` in
shipped sources. Focus titles are rendered only as SwiftUI `Text`, never interpolated into a notice
(`NoticeBannerView.swift:26-37`). Entitlements remain limited to `com.apple.security.app-sandbox`
with no network or file-access keys. The §8-deferred F18–F20 are unchanged and stay deferred.

## Resolution

All 12 findings → **fix now** (Tech Lead, 2026-08-05). None deferred, none dismissed.

## Corrections found while fixing (added 2026-08-05, post-`implement`)

Two findings were right about the symptom but wrong about the cause. Recorded here so the next
reader trusts the fix, not the original diagnosis:

- **F27's cause was mostly elsewhere.** The record blamed `CompositionDegradedStoreTests.swift:20`
  calling `makeStoreContainer()` bare. That was real and is fixed — but it was the smaller half.
  `App/FocusBarTests` is a **hosted** bundle, so `xcodebuild test` launches the app itself and runs
  `applicationDidFinishLaunching`, which built the production container while unsandboxed. Fixing
  only the test still left the store being recreated on every run; the delegate now skips
  persistence setup under the test harness. Consequence for the verdict: the shipped, signed,
  sandboxed app never resolved to that path, so this was a **test-harness artifact, not a defect in
  shipped behaviour** — AC-08's stated property held in production throughout. It was still session
  data written where AC-08 says none goes, so the fix stands.
- **F29's suggested fix does not work.** The record proposed serializing container creation behind a
  lock. Implemented and measured: **2 crashes / 25 runs**, because SwiftData performs the store load
  *outside* `ModelContainer.init`, where such a lock cannot reach. `--no-parallel` measured **0 / 25**
  and is what shipped. A stress test written against the lock hypothesis never went red and was
  deleted rather than kept as false assurance.
  > **Correction (round 3, F37).** That last sentence was false when written: the `rm` was
  > interactive, received no input, and did not delete the file, so `ContainerCreationSafetyTests.swift`
  > was committed in R18 and asserted the *opposite* of the Makefile's premise for a further round.
  > It is deleted for real in R19, verified by listing the directory rather than by trusting a
  > command's exit status.

## Gate

**CHANGES REQUESTED** — F22–F33 return to `implement`. Ship is blocked until F22–F26 (stage 1) and
F27–F28 (the AC-08 boundary) are green, with F29–F33 in the same pass. Re-review the changed surface
afterwards.
