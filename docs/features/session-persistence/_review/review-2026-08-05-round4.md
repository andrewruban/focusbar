# Review (round 4) — session-persistence — 2026-08-05

**Verdict: CHANGES REQUESTED**

| | |
|---|---|
| Scope | `git diff 14e4984..HEAD` on `sdd/session-persistence` — 38 commits, 50 files, +5580 / −65 |
| Reviewers | two clean-context `sdd:reviewer` passes (opus, effort high): stage-1 AC trace, stage-2 quality |
| Baseline read | `spec.md`, `sad.md`, `data-model.md`, `test-plan.md`, `tasks.json`, `adr/0001`–`0005`, `CONTEXT.md`, review records rounds 1–3, `timer-core/contracts/public-api.md`, AC-08 evidence report, `Makefile`, `project.yml`, `.gitignore` |
| Findings | 9 (5 stage-1, 4 stage-2) — 9 fix now, 0 deferred, 0 dismissed |
| Gate | `make test` green (86 + 24 package, 131 app); `make vet` clean; 10 consecutive full-gate runs, 0 failures |

Round 3's eleven findings (F34–F44) are **closed**, two with residuals that became F46 and F48.
Both reviewers independently re-derived R19's four launch-wiring mutation arguments and confirmed
they hold, and both confirmed `chainedThrowing` is sound on every axis checked — no re-entrancy, no
deadlock, no unbounded chain growth, per-call error boxes, `pendingWrite` assigned before the first
suspension, and no AC-observable change (reconcile happens before the chained write, so a wake
behind a slow transition write still shows the realigned time immediately).

**R19–R21 introduced no new functional defect.** What they did introduce is one more overclaiming
comment (F46) and one misdescribed test mechanism (F48).

**The headline finding is pre-existing and was missed by all three earlier rounds.** F45 is a silent
total-loss path — the failure N1 exists to prevent — reachable by quitting shortly after launch.

## AC coverage

| AC | Code | Test | Verdict |
|---|---|---|---|
| AC-01 | `SessionPersistenceCoordinator.swift:211-241`; `FocusBarApp.swift:75-84` | `CompositionPersistenceTests.swift:50-112`; `PopoverNoticeSeamTests.swift:63-100` | **PARTIAL — F45, F46, F47** |
| AC-02 | `SessionPersistenceCoordinator.swift:271-313`; `AppLifecycleObserver.swift:12-22` | `CompositionPersistenceTests.swift:79-89`; `SessionPersistenceWakeSafetyTests.swift:16-83` | SATISFIED |
| AC-03 | `SessionStore.swift:43-64,148-175` | `SessionPersistenceHistoryRoundTripTests.swift:34-121` | SATISFIED (F48 is comment-level) |
| AC-04 | `SessionPersistenceCoordinator.swift:185,218-230` | `SessionPersistenceRestoreMatrixTests.swift:89-107` | SATISFIED |
| AC-05 | `SessionPersistenceCoordinator.swift:200-216,242-262` | `SessionPersistenceUnrestorableResetTests.swift:41-179` | PARTIAL — F46 |
| AC-05b | `SessionStore.swift:66-79`; coordinator `:368-381` | `SessionStoreTests.swift:85-111`; `SessionPersistenceWriteFailureDeliveryTests.swift:179-195` | PARTIAL — F46 |
| AC-06 | `SessionStore.swift:43-64`; `StoredFocusSession.swift:8` | `SessionPersistenceRestoreMatrixTests.swift:217-227` | SATISFIED |
| AC-06b | `SessionStore.swift:57-63` | `SessionPersistenceRestoreMatrixTests.swift:187-214` | SATISFIED |
| AC-07 | `StoredLiveSnapshot.swift:5-10,16`; `SessionStore.swift:116-127` | `SessionPersistenceCancelExitTests.swift:41-71` | SATISFIED |
| AC-08 | `FocusBar.entitlements:5`; `FocusBarApp.swift:116-135,184` | evidence report `:75-101`; `CompositionDegradedStoreTests.swift:43-68` | SATISFIED — F49 (robustness) |
| AC-09 | `SessionPersistenceCoordinator.swift:185` | `SessionPersistenceRestoreMatrixTests.swift:43-159` | SATISFIED |
| AC-09b | engine clamp, unmodified | `SessionPersistenceRestoreMatrixTests.swift:69-73` | SATISFIED |
| AC-10 | `SessionPersistenceCoordinator.swift:387-410` | `SessionPersistenceWriteFailureTests.swift:10-103`; `CompositionDegradedStoreTests.swift:70-107` | SATISFIED |

**Use-case trace — clean.** Every §4 story reaches ≥1 AC, a §6 flow, code and a real test. US-01
carries F45's gap; US-04 carries F46's.

**Contract fidelity holds.** ADR-0001, ADR-0002 (one `save()`, guarded by real mid-write injection),
ADR-0003, ADR-0004, ADR-0005. `data-model.md` matches the shipped `@Model` types field for field.
The frozen `timer-core` API is consumed read-only. No test was disabled, skipped or weakened by
R19–R21.

## Findings

### Stage 1 — fix now

- **[F45] ⌘Q during the launch restore's read overwrites the retained session with idle** —
  `App/FocusBar/Session/SessionPersistenceCoordinator.swift:320-329` (against `:154-157`, `:222`);
  AC-01, spec N1 and §6 "Durability at graceful quit". `flushBeforeExit()` awaits `pendingWrite`
  and then **unconditionally** writes `controller.snapshot()`. Between the start of
  `store.loadLiveSnapshot()` and the assignment of `pendingWrite` inside `chainedThrowing`,
  `pendingWrite` is `nil` and the engine is still at its construction-time `.idle`. A terminate in
  that window — ⌘Q shortly after launch, a logout or restart, or simply a slow cold read, which
  spec §6 budgets at up to 500 ms with 1000 stored records — makes the flush upsert the singleton
  row (`SessionStore.swift:117-127`) with the idle payload, destroying the retained snapshot;
  `applicationShouldTerminate` then replies and the process exits. The next launch opens idle: the
  silent total loss N1 forbids, and the exit-side twin of F16. Pre-existing; R20 narrowed the window
  rather than creating it. No test covers it — `exitFlushAwaitsInFlightRestoreWrite`
  (`SessionPersistenceLifecycleRaceTests.swift:175`) flushes only *after* `waitUntilWriteBegins()`,
  i.e. after the reconcile has already been applied. **Fix (agreed):** both guards — retain the
  launch restore `Task` (the handle exists as `AppComposition.PersistenceWiring.restored`, currently
  discarded in production) and await it before the flush, **and** skip the flush write while no
  restore has been applied.
- **[F46] F39 is closed for the happy paths only — the AC-05 reset write and all three notice writes
  are still off-chain, while the comment claims otherwise** —
  `App/FocusBar/Session/SessionPersistenceCoordinator.swift:253`, `:362`, `:372`, `:402` against the
  comment at `:47-49`; AC-05, AC-05b, AC-01. The unreadable-snapshot branch writes the reset **and**
  its `.unrestorableState` notice with a bare `saveLiveSnapshot`, and `queueNotice` /
  `checkHistoryForDamage` write their flags with bare `setNoticePending`. None sets `pendingWrite`,
  so `flushBeforeExit()` drains past all of them — precisely the loss F39 described. The comment
  added by R20 reads "**Every** owed write links onto it — transition, restore and wake alike",
  which is untrue of exactly these sites; `:253` is a restore write. **Fix:** route `:253` through
  `chainedThrowing`; chain the notice writes or narrow the comment to what is actually true.
- **[F47] `applicationShouldTerminate` is still executed by no test — F34's named residual** —
  `App/FocusBar/FocusBarApp.swift:201-208`; AC-01, spec §6, `sad.md` §8. R19 extracted the launch
  wiring but left the terminate hook where F34 found it; no test constructs `AppDelegate` or reaches
  this method. Replacing `.terminateLater` with `.terminateNow` leaves all 131 app tests green while
  silently dropping the final snapshot — the one §6 row this hook exists to satisfy. Deleting
  `NSApp.reply(toApplicationShouldTerminate: true)` likewise stays green while hanging the app on
  every ⌘Q. The `flushBeforeExit` unit tests prove the coordinator awaits, not that the delegate ever
  calls it. **Fix:** extract a testable seam as `wirePersistence` was, and assert both that the flush
  is awaited before the reply and that the reply fires exactly once.
- **[F48] The relaunch tests' stated mechanism does not happen** —
  `App/FocusBarTests/SessionPersistenceHistoryRoundTripTests.swift:53,101-103` with `:42,:91`; AC-03,
  spec §6. `store = nil` cannot release the first `ModelContainer`: the coordinator holds the store
  strongly (`SessionPersistenceCoordinator.swift:13`) and is a live local for the rest of the case,
  so the release is left to ARC's last-use behaviour — in a Debug test build it typically does not
  happen. The round trip **is** genuine (the second `makeTestContainer(at: url)` builds an
  independent persistent-store stack with no shared cache, so the assertions can only pass on bytes
  committed to the file), but the comment credits the wrong mechanism, and two live containers over
  one sqlite file is the concurrency shape `Makefile:27-35` documents as unsafe. **Fix:** scope
  session 1 inside a `do { … }` block that ends before the reopen, so the release is deterministic.
- **[F49] The AC-08 guard slurps and hard-fails on unrelated store files** —
  `App/FocusBarTests/CompositionDegradedStoreTests.swift:57-62`; AC-08. For any pre-existing
  `default.store`/`-wal`/`-shm` belonging to another SwiftData app, `try Data(contentsOf:)` reads the
  whole file into memory (routinely hundreds of MB) and, if unreadable for any reason, throws and
  reddens the gate for a cause unrelated to FocusBar. The content check itself is sound and does
  close F40's blind spot. **Fix:** `Data(contentsOf:options: .mappedIfSafe)` inside `try?`, so an
  unreadable stray is skipped rather than failing the suite.

### Stage 2 — fix now

- **[F50] `dismissNotice`'s comment claims the deliberately-deferred F19 behaviour is implemented** —
  `App/FocusBar/Session/SessionPersistenceCoordinator.swift:359-363` vs `spec.md:307-311`. The
  comment says the notice is "cleared in memory regardless of whether the durable clear lands" —
  that is F19's *proposed* resolution, still open in §8. The code only removes from
  `undurableNotices`; when the durable clear fails for a notice that **is** durable,
  `refreshPendingNotice()` re-reads the store, finds it, and re-sets `pendingNotice`. Dismissal is
  non-functional in exactly the case the comment says it is not. (Not re-raising F19 — only the
  comment asserting it is closed.) **Fix:** restate the comment, or implement it and strike the §8
  item.
- **[F51] Two suites post a process-global wake notification into every live observer in the bundle**
  — `App/FocusBarTests/CompositionPersistenceTests.swift:80-82` and
  `App/FocusBarTests/SessionPersistenceCoordinatorTests.swift:373`. `AppLifecycleObserver.swift:14-17`
  subscribes on `NSWorkspace.shared.notificationCenter` with `object: nil`, so a post from either
  case fires `realignAfterWake()` on the other suite's coordinator whenever their observers overlap.
  Swift Testing parallelises the app bundle — `Makefile:38`'s `--no-parallel` reaches SwiftPM only,
  and `test-app` has no equivalent. Idempotent today, so the gate is green, but it is an untracked
  cross-test channel that R19 widened by adding the second poster. **Fix:** inject a per-test
  `NotificationCenter` into `AppLifecycleObserver`.
- **[F52] `_ = observer` is not a lifetime guarantee, and the case is now redundant** —
  `App/FocusBarTests/SessionPersistenceCoordinatorTests.swift:370-374`; AC-02. `NotificationCenter`
  retains only the block, which captures `[weak self]`, so if ARC releases `observer` at last use the
  `deinit` unregisters before the post lands. Every other case in the file uses
  `withExtendedLifetime`. R19's `CompositionPersistenceTests.swift:79-89` now asserts the same wiring
  strictly harder. **Fix:** `withExtendedLifetime`, or delete as subsumed.
- **[F53] `flushBeforeExitAwaitsCompletion` is a timing race that can pass vacuously, and adds a
  third competing store double** — `App/FocusBarTests/SessionPersistenceCancelExitTests.swift:80-86`
  with `:10-35`; AC-01. It depends on a 20 ms sleep landing inside `SlowSessionStoring`'s 80 ms
  write; on a stalled host the transition write completes first and the assertion holds even if
  `flushBeforeExit()` awaited nothing — the same shape as round-2's F31, which R20 solved elsewhere
  with the write-began handshake. `SlowSessionStoring` is now a strict subset of
  `DelayedSessionStoring`. **Fix:** fold onto `DelayedSessionStoring` + `waitUntilWriteBegins()` and
  delete `SlowSessionStoring`.

### Round-3 closure verdicts

All eleven **CLOSED**: F34 (four wiring mutations independently re-derived; residual → F47), F35
(re-renders the dismissed coordinator; no longer self-comparing), F36 (disk round-trip genuine;
mechanism misdescribed → F48), F37 (file confirmed gone; round-2 record corrected), F38, F39
(partial → F46), F40 (robustness → F49), F41, F42, F43, F44.

### Checked and clean

`chainedThrowing` is sound: no re-entrancy, no deadlock, no unbounded growth, per-call `ThrownError`
boxes, `pendingWrite` assigned before the first suspension, ordering preserved, and
`consecutiveFailures`/`lastAttemptedSnapshot` still correct behind a slow earlier write.
`saveLiveSnapshot(markingPending: nil)` preserves existing notice flags, so a flush landing after a
notice write cannot erase it. `MenuBarController.popoverContentHeight` is the appropriate seam — the
content is type-erased through `AnyView`, so height is the only available discriminator, and it
matches the pre-existing `isPopoverHosted` precedent. Module boundaries hold. Repo hygiene is clean.
The §8-deferred F18–F20 remain deferred by decision.

## Resolution

All 9 findings → **fix now** (Tech Lead, 2026-08-05). None deferred, none dismissed.

## Gate

**CHANGES REQUESTED** — F45–F53 return to `implement`. Ship is blocked until F45 (the N1 loss path),
F46 and F47 are green, with F48–F53 in the same pass. Re-review the changed surface afterwards.
