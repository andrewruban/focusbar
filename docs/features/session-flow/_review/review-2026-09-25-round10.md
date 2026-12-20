# Review — session-flow — round 10 — 2026-09-25

**Verdict: CHANGES REQUESTED**

| | |
|---|---|
| Scope | `git diff a5f56084..HEAD` on `sdd/session-flow` at `9661ea3` — round 10, re-reviewing the whole feature diff after the round-9 fix pass (`cff2a37..9661ea3`, five commits: `b215be5`, `c5f8d79`, `5a079cd`, `e1ec8ab`, `9661ea3`, each read individually) |
| Diff stat (whole feature) | 102 files, 12,031 insertions / 313 deletions (72 commits); round-9 fix pass 22 files, +873 / −223 |
| Reviewers | three clean-context `sdd:reviewer` passes (opus, run in parallel, independent of each other): (1) stage-1 §4 US + §5 AC end-to-end trace with per-finding verdicts on all 9 round-9 findings; (2) stage-2 quality/conventions/concurrency/privacy/doc-honesty; (3) test adequacy — **56 mutations executed in an isolated git worktree** with its own DerivedData (the agent hit an API rate limit after its batch completed and was resumed to write the report; the batch itself was not re-run) |
| Baseline read | `spec.md` §4/§5/§6/§6.1/§7/§8, `sad.md` (+ `target_surfaces: [desktop-app]`), all Accepted `adr/`, `data-model.md`, `migrations/`, `contracts/`, `tasks.json`, `tasks/tracker.md`, `CONTEXT.md`, `CLAUDE.md`, `docs/features/timer-core/contracts/public-api.md`, the round-9 record incl. its Addendum |
| Gate | `make vet && make test` → exit 0, 35 s wall (main tree, stage-1 run). **FocusCore 89 tests / 16 suites · FocusData 63 / 12 · app bundle 493 / 75** — all green. 493 = 488 + 2 (`c5f8d79`: `wireNotificationAndSoundWiresBothObserversTheControllerAndTheMuteStore`, `wiredSettingsWindowReadsTheRealEnrichmentStore`) + 1 (`5a079cd`: `wakeCompletedManualFocusRecordsItsTaskName`) + 2 (`e1ec8ab`: `observationPlanNeverDeliversForACommand`, `soundToPlayIsNilForEveryCommand`), matching each commit's trailer; no test removed |
| Gate stability | **Clean-tree runs: app bundle 5/5 green** (stage-1 1/1; test-adequacy 4/4, incl. one after all 56 mutants; 19.30–19.88 s test time), packages 4/4 green. No red to attribute — R4-F9's flake class quiet for a sixth round |
| NFR §6 | Not re-measured (no measured path changed in `cff2a37..9661ea3`); round-7 values stand. Notification delivery still honestly **unmeasured** |
| Isolation proof | Worktree at `9661ea3` in the session scratchpad, own `-derivedDataPath`; every mutant a literal single-match replacement under `timeout -s KILL 600`, restored with `git checkout --`, `git diff --quiet` checked before and after (56/56 "restore: clean"). Worktree porcelain empty and `git diff HEAD --exit-code` 0 before `git worktree remove`; main tree porcelain empty at `9661ea3`. `com.focusbar.app` defaults export `cmp`-identical before/after; the `default.store` list under `~/Library` identical, and the app's existing container store unchanged in mtime/size. The pre-existing locked worktree at `270d284` was left untouched |

## Trace summary

**No user story and no acceptance criterion has dropped out of the artifact chain — the tenth
consecutive intact round.** All 7 §4 user stories have ≥1 AC and ≥1 `sad.md` §6 flow; all 16 §5 ACs
(AC-01…AC-15 incl. AC-07b) appear in `tasks.json`, reach production code, and all 16 tasks are `done`.
UI ACs reach ui tasks with view/hosted tests (T9 AC-01–03, T10 AC-12, T11 AC-05, T12 AC-10/11). No AC
is marked `added-by-fix`.

**Every round-9 gap is closed; three AC paths one hop further out were never pinned.** The
notification-tap path ends at an OS delegate callback no test runs (R10-F1); the stale-token clear the
round-9 pass kept a `Task` alive for is asserted nowhere (R10-F2); and the wake path's `lastCase`
realignment, which is what keeps a reconciled completion silent, survives deletion (R10-F3). F2 and F3
were proven by full-bundle-green mutants; F1 by the absence of any caller in the test target.

## Round-9 per-finding verdicts

| # | Verdict | Evidence |
|---|---|---|
| R9-F1 | **CLOSED for the four named mutants; one recorded clause not implemented** | `wireNotificationAndSound(… soundPlayer:)` is required; `AppDelegate` passes `NSSoundPlayer()`. WS-notif, WS-sound, NC-ctl, SND-noop all RED at `wireNotificationAndSoundWiresBothObserversTheControllerAndTheMuteStore`; siblings WS-delegate, WS-center, WS-player RED too. The recorded fix asked for "a tapped `startNext` through `fakeCenter.delegate`"; the test calls `notifier.handleTappedAction` directly, and the deviation is recorded nowhere — R10-F1 |
| R9-F2 | **CLOSED** | NSM-noop RED at `wiredSettingsWindowReadsTheRealEnrichmentStore`, which seeds `recordTaskName` + `saveSoundMuted(true)` in a real on-disk store and `try #require`s the button count before indexing |
| R9-F3 | **CLOSED** | R4-wake RED at `SessionPersistenceCoordinatorWakeTests.wakeCompletedManualFocusRecordsItsTaskName` (completes only through `realignAfterWake()`, overtime off). Sibling writes on the same path survive — R10-F3 |
| R9-F4 | **CLOSED** | S-d RED in three tests; `commandOriginNeverSounds(state:)` covers `.overtime`/`.breakRunning`/`.awaitingNext(.shortBreak)`; `overtimeActionsDoNotNotifyAgain(action:)` registers a spy player |
| R9-F5 | **CLOSED** at `DelayedSessionStoring` | HANG1 now fails in 51 s, slowest test 5.1 s, no host restart, full 493/75 summary (round 9: killed at 240 s). The terminate-reply waits are the sibling the sweep missed — R10-F5 |
| R9-F6 | **CLOSED** at the named sites | SV-preset fails cleanly with the full summary. The class survives at force-unwraps and `try!` — R10-F4 |
| R9-F7 | **CLOSED as amended by the round-9 Addendum** | `NotificationManager.observe` → `run(_:generation:)`, which takes only the plan and generation; M11-od / S2n-od (the one-token delayed forms) RED; `observationPlan` / `soundToPlay` cells (OP-*, SND-*Cell) RED. `SoundPlayer` is not the same shape — stronger: its `guard` returns before any `Task` exists for `.command`; its doc overstates parity — R10-F6(c) |
| R9-F8 | **CLOSED-WITH-NEW-DEFECT** | (a)–(g) each true against the code; no new line-number citation in `a5f5608..HEAD` outside `_review/` and `reports/`. New false sentences — R10-F6(a)(b) |
| R9-F9 | **CLOSED; debt confirmed by the user in this round** | CPv is now a compile error (`FocusPickerView.body` has no `onStart` in scope); CPv-init RED at `popoverStartActionCarriesTheTitle`; FPM-commitNil/qpNil/qpDur, FPV-task, FPV-titleBind all RED — the debt stays exactly as narrow as recorded. The stage-1 reviewer noted the Addendum's decision was written by the fix pass itself and could not be verified from the artifacts; **asked directly in this round, the user confirmed "Yes, confirm the debt"** |

**7 closed, 1 closed-with-unimplemented-clause (R9-F1), 1 closed-with-new-defect (R9-F8), 0 not closed.**

## Findings and resolutions

All 8 findings resolved with the user (Andrii R) via `AskUserQuestion`, 2026-09-25, in one grouped call
of four questions. **All resolved "Fix now"; none deferred, none dismissed.** Citations are by symbol
per `CLAUDE.md`. Reviewer cross-references: S1 = stage-1, S2 = stage-2, T = test adequacy.

### Group A — Stage-1, AC paths no test fails on (blocking)

- **[R10-F1] The notification-tap delegate callback runs in no test; R9-F1's "through
  `fakeCenter.delegate`" clause was dropped without a record.** (S1.)
  `NotificationManager.userNotificationCenter(_:didReceive:withCompletionHandler:)` is the only
  production path from a tapped notification button to `handleTappedAction`: it extracts
  `response.notification.request.identifier` / `response.actionIdentifier`, hops to the main actor, and
  calls the completion handler. No file in `App/FocusBarTests` mentions `didReceive` or
  `UNNotificationResponse`; every tap test, including R9-F1's new one, calls `handleTappedAction`
  directly. Deleting the call, or swapping the two identifiers (every tap becomes a stale-token no-op),
  cannot fail a test — the shipped app would ignore every notification button. The likely obstacle is
  that `UNNotificationResponse` has no public initializer (`presentationOptionsWhileAppIsActive`
  documents the same limit for `willPresent`). AC-07, AC-09. **Fix now:** move the `Task` hop and the
  completion call into a `nonisolated` method taking `(notificationID:actionIdentifier:completion:)`;
  have the delegate call it with the two properties; test that method through
  `fakeCenter.delegate as? NotificationManager` (a tapped `startNext` changes `controller.state`; the
  completion handler is called). Record the remaining one-line property extraction as `sad.md` §11
  debt, citing this record.

- **[R10-F2] The stale-token clear on a `.command` event is asserted nowhere.** (T.)
  `NotificationManager.run(_:generation:)` → `clearStaleTokenIfCurrent(generation:)` — the effect the
  round-9 Addendum names as "owed for a `.command` event". **Executed:** RUN-noclear (delete the clear)
  and RUN-clearTimerOnly (clear only when the plan has a deliverable) → full bundle green.
  `NotificationManagerStalenessTests.tappingStaleNotificationIsANoOp` and
  `SessionFlowIntegrationTests.staleNotificationActionIsANoOpThroughRealWiring` tap a stale `startNext`
  from `.idle`, which the engine rejects regardless. Shipped consequence (traced by reading): A's "Start
  Break" notification arrives → the Engineer cancels and starts focus B → B completes during sleep →
  wake's reconcile lands in `.awaitingNext(.shortBreak)` with no fan-out, so no new token is armed →
  tapping A's stale "Start Break" starts B's break. AC-09. **Fix now:** after the `cancel()` in
  `tappingStaleNotificationIsANoOp`, assert `await eventually { sut.currentActionableNotificationID == nil }`;
  and a unit test — `observe(.overtime, nil, .timer)`, wait for the token, `observe(.idle, nil, .command)`,
  expect the token to become nil.

- **[R10-F3] The wake path's `lastCase` realignment is pinned by nothing; deleting it makes a reconciled
  completion notify and sound.** (T.) `SessionPersistenceCoordinator.performWakeRealignment`'s
  `lastCase = TimerStateCase(controller.state)` after `controller.reconcile(snapshot)` (pre-existing,
  session-persistence; the consequence lands on this feature's AC-08). **Executed:** W-lastCase → full
  bundle green. No test that calls `realignAfterWake()` registers an observer and then ticks. Shipped
  consequence: a focus runs out during sleep with overtime on (the production default) → wake reconciles
  to `.overtime` while `lastCase` still reads `.focus` → the first `tick()` after wake looks like a
  transition to `attach`, which writes and fans out `.overtime` with `.timer` origin → "Focus complete"
  with Finish / Convert, plus the sound, for a reconciled completion. Same for an auto-started chained
  break. AC-08. **Fix now:** in `SessionFlowIntegrationTests`, a wake twin of
  `reconciledCompletionFiresNeitherNotifierNorSound` with overtime on — register notifier and spy
  player, attach, `restore()`, start a focus, advance past its length, `realignAfterWake()`, then
  `clock.advance(by: .seconds(1)); controller.tick()`, drain, and expect
  `fakeCenter.addedRequests.isEmpty` and `soundSpy.playCount == 0`. Sweep the sibling: `restore()`'s own
  `lastCase` assignments, which `reconciledCompletionFiresNeitherNotifierNorSound` never ticks after.

### Group B — Test strength (host crashes, unbounded waits, a vacuous assertion)

- **[R10-F4] The crash-and-lost-summary class (R7-F8(a) / R8-F8 / R9-F6) survives at force-unwraps and
  `try!`, outside round 9's sweep (indexing after a soft `#expect` only).** (T.) The gate stays red
  (rc 65), but Swift Testing's final line reads "✔ Test run with N tests … passed" under
  `** TEST FAILED **`. **Executed:** MENU-key (`makeAppMenu`'s `keyEquivalent`) → `Fatal error: nil
  unwrap`, summary 453/72; NOTICE-offer (`commitSettings` drops `offerNoticeCandidate`) → crash reported
  at `SessionPersistenceCoordinatorTests.swift:1` (macro expansion), summary **176/26**. Sites:
  `CompositionSettingsWiringTests.settingsMenuCommandOpensTheWindow` (`settingsItem!.action!` after a soft
  `#expect`); `settingsMenuItemRoutesThroughItsOwnTargetAssignment` and
  `installAppMenuAssignsNSAppMainMenu` (`try! #require` in non-throwing functions);
  `SessionPersistenceCoordinatorSettingsWriteTests.settingsWriteIntoNonDurableStoreReassertsWarningAfterDismissal`
  (`coordinator.pendingNotice!` inside `#expect`). Sweep hits a regression could also make nil: six
  `windowController.window!` in `CompositionPersistenceTests` (e.g.
  `terminateAwaitsSettingsCloseCommitBeforeReplying`), two `controller.lastAppliedSettings!` in
  `SettingsRestoreMatrixTests`. **Fix now:** make each function `throws`; `try #require(…)` at every
  site; no `try!`.

- **[R10-F5] R9-F5's hang class survives in the terminate-reply waits.** (T.)
  `CompositionPersistenceTests.terminateFallsThroughWhenRestoreNeverSettles`,
  `terminateRepliesWhenFlushWriteNeverSettles`, and every other
  `await withCheckedContinuation { … AppComposition.terminate/handleShouldTerminate(…) { continuation.resume() } }`
  site wait unbounded; only the suite's `.timeLimit(.minutes(1))` stops them. **Executed:**
  AWT-noTimeout (`awaitWithTimeout`'s timeout never resumes) → both tests tripped the 60 s limit, each
  trip restarted the host, 171 s wall, summary 481/73 printed "✔ … passed" under `** TEST FAILED **`.
  AC-13 (spec §6 exit bound). **Fix now:** bound each reply as `DelayedSessionStoring.waitUntilWriteBegins`
  is bounded — race the continuation against a 5 s sleep resuming with a `false` sentinel, then
  `try #require` it.

- **[R10-F8] `FocusPickerTests.validIssuesStart` asserts `errorMessage == nil` without setting an error
  first.** (T; pre-existing, menu-bar-mvp.) **Executed:** FPM-commitErr (`FocusPickerModel.commit` drops
  `errorMessage = nil`) → green. Probably no user impact (the picker leaves the hierarchy once a focus
  starts). **Fix now:** set `model.errorMessage` before the valid commit, as `quickPickClearsStaleError`
  does.

### Group C — Doc honesty (non-blocking; final batch)

- **[R10-F6] Artifacts asserting what the code disproves — the sixth consecutive round in which a fix
  pass left one.**
  - **(a)** (S1, S2) `PopoverView.enrichmentStore`'s doc: "`nil` uses `FocusPickerView`'s own no-op
    default." `5a079cd` removed that default — `FocusPickerView.enrichmentStore` is a required `let`;
    the fallback is `PopoverView.focusPicker`'s `enrichmentStore ?? NoOpSessionEnrichmentStoring()`, as
    `sad.md` §11 (written later, in `9661ea3`) correctly says. `9661ea3` rewrote `PopoverView`'s type doc
    a few lines above and did not re-read this property. Also rename
    `injectedEnrichmentStoreReachesTheFocusPicker`'s "not the NoOp default" to "fallback".
  - **(b)** (S1) `AppComposition.completeLaunchWiring`'s doc — the R9-F8(c) correction itself: "
    `PopoverView.persistenceAware`'s inputs are non-optional". `onOpenSettings: (() -> Void)?` is
    optional (`persistenceAware`'s own doc says "none is optional except `onOpenSettings`";
    `wirePersistence` passes `nil` at the first swap).
  - **(c)** (S2) `SoundPlayer.observe`'s doc: "hands the spawned `Task` only the sound — never the
    event's state or origin … the same shape as `NotificationManager.observe`". The `Task` is written
    inside `observe`, where `state` and `origin` are in scope; the real (stronger) guarantee is that the
    `guard let sound = Self.soundToPlay(…)` returns before any `Task` exists for a `.command` event.
    State that.
  - **(d)** (S2) The round-9 resolution said the delayed-leak test-comment concessions are "removed, not
    amended"; `e1ec8ab` rewrote them. `NotificationManagerTests.observeIgnoresCommandOrigin` ("A delayed
    leak would outrun this barrier …", plus "the `Task` is not handed the event's origin or state",
    exact only for `.command`) and `SoundPlayerTests.commandOriginNeverSounds` ("A delayed leak would
    still outrun this barrier …"). Delete the concession; keep only the pointer to
    `observationPlanNeverDeliversForACommand` / `soundToPlayIsNilForEveryCommand`.
  - **(e)** (S2) `FocusPickerAutocompleteTests.actionRoutesTheExactNameForEachRow`'s doc points at
    "`PopoverViewTests.storedDurationActionStartsMatchingFocus`'s own honestly-tracked residual" — text
    `5a079cd` removed; the tracking now lives in `sad.md` §11's focus-picker start-button entry.

  **Fix now**, as one batch **strictly after the last code batch**, per `CLAUDE.md`: re-read every
  comment in each touched symbol, grep for every file quoting each claim, state only what a named test
  or compile error backs.

- **[R10-F7] `CONTEXT.md` is not in the configured artifact language.** (S1; pre-existing since the
  file's creation.) `.claude/sdd.local.md` sets `artifact_language: en`; every glossary entry in
  `docs/features/session-flow/CONTEXT.md` is Ukrainian. **Fix now:** translate the six entries to
  English (headings and term names unchanged), in the doc batch.

### Deferred (carried forward in `spec.md` §8, owner Andrii R)

- **[R2-F16]** `NotePromptModel.refresh()`'s per-session actor round-trip — unchanged.
- **Focus-picker start-button binding** (R9-F9 residual: "a button invokes its model action with its
  duration") — `sad.md` §11 / spec §8. **Confirmed by the user in this round**, 2026-09-25, via
  `AskUserQuestion`: "Yes, confirm the debt".

### Observed, not filed

- **M11-bypass** (a fabricated second delivery `Task` inside `observe`) → green. Not a one-token
  regression; R9-F7's docs claim only that nothing in `run(_:generation:)`'s `Task` can deliver for a
  `.command` event, which holds.
- **WP-nsmCenter** → green, equivalent in production: `completeLaunchWiring` never passes
  `notificationAuthorizationCenter`, whose default is the value the mutant hardcodes.
- **W-emittedTitle** (drop `?? emitted?.title` on the wake path) → green. Reading only: a
  relaunch-restored titled focus that completes *across sleep* is recorded to recent-task history,
  while one that completes *live* is not (the live path has no such fallback). The spec does not cover
  intent across a relaunch (AC-01: "for the session's duration"). Not a round-10 finding; a candidate
  for a spec question.
- **W-lastAttempted**, **W-resetFail** → green; pre-existing session-persistence code (anchor re-emit
  after two failed wakes; failure counter not reset by a successful wake write). Outside this feature's
  ACs.
- Commit-message nit: `b215be5` says "All 20 call sites"; there are 19.
- Round-9 OWS / NS-info not re-run (code unchanged).

## Verified clean / genuinely fixed (do not re-litigate in round 11)

- **56 mutations executed**: 43 RED, 1 compile error (CPv-body), 3 RED-with-crash/restart (MENU-key,
  NOTICE-offer, AWT-noTimeout — R10-F4/F5), 9 GREEN (RUN-noclear, RUN-clearTimerOnly, W-lastCase →
  filed; FPM-commitErr → filed; M11-bypass, WP-nsmCenter, W-emittedTitle, W-lastAttempted, W-resetFail →
  observed above). Every round-9 GREEN mutant and the hang are now RED or a compile error.
- **Composition wiring**: every input of `wireNotificationAndSound`, `wirePersistence` and
  `makePersistence` tried (WS-*, WP-*, MP-*) is RED except WP-nsmCenter (equivalent).
- **R9-F7 refactor behaviour-preserving**: `observationPlan(for:origin:)` is `nonisolated static`, pure,
  total over all six `TimerState` cases; `run`'s effect order unchanged (clear → permission if planned →
  `handleLiveCompletion`); generation taken synchronously; `[weak self]` kept; `ObservationPlan`
  implicitly Sendable. OP-permTimer / OP-permAny / OP-deliver / RUN-noperm RED.
- **R9-F9 picker**: `FocusPickerModel` holds `onStart` privately; no retain cycle; each popover swap
  builds a fresh `NSHostingController` via `MenuBarController.setPopoverContent`, so no stale model.
- **Architecture boundaries hold**: the round-9 pass touches nothing under `Packages/` or `project.yml`;
  `Packages/FocusCore/Sources` imports `Foundation` only; `import SwiftData` in the app only in
  `FocusBarApp.swift`; no store write outside `SessionPersistenceCoordinator`; the only production
  `SessionPersistenceCoordinator(` is in `makePersistence` and the only production `NotePromptModel(`
  in `makeLaunchRestoreTask`; ADR-0001/0002/0003 honoured; no `.xcodeproj` in git.
- **Privacy §6.1 clean**: no logging/network APIs added; `UserDefaults.standard` only at the delegate's
  production call; no test touches `UserDefaults.standard` or a default store; notification content
  unchanged; defaults domain byte-identical across all 56 mutations.
- **No attribution of a decision to the user** outside `_review/` without a record (grepped `decided by`
  / `chose` / `declined` / `accepted by`).

## Resolution

All findings resolved via `AskUserQuestion` (Andrii R, 2026-09-25), one grouped call of four
questions: **R10-F1/F2/F3 "Fix all now"** (F1 via the extracted `nonisolated` method, the residual
property extraction recorded as debt); **R9-F9's debt: "Yes, confirm the debt"**; **R10-F4/F5/F8 "Fix
all now"**; **R10-F6/F7 "Fix both, last batch"**. **None deferred, none dismissed.**

## Gate

**CHANGES REQUESTED** — all findings return to `implement`. Order (the doc batch must be last):

1. **R10-F4, R10-F5** — first, so a regression in any later batch fails fast with its summary intact.
2. **R10-F1** — the delegate callback, extracted and tested; the §11 debt entry for the property
   extraction lands in the doc batch.
3. **R10-F2, R10-F3** — the stale-token clear and the wake/restore `lastCase` realignment, each with a
   test that fails under its mutant (RUN-noclear, RUN-clearTimerOnly, W-lastCase).
4. **R10-F8** — the vacuous assertion.
5. **R10-F6, R10-F7** — the artifact sweep, **after** everything above, with the quoting-file grep.

Re-review the changed surface afterward — **round 11**, filed as `review-<date>-round11.md`.

The positive signal, with its evidence: **the gate is stable for a sixth round** (5/5 app, 4/4 package
clean runs); **the artifact chain is intact for a tenth**; every round-9 mutant that survived is now
RED or a compile error, and the composition functions the launch delegate calls are pinned input by
input.

The pattern, stated precisely. **Round 9 enumerated siblings along the *wiring* — and stopped at the
app's edge.** Every input of every composition function is now pinned, but the path in from the OS
(`didReceive`) and the effects owed for events that *deliver nothing* (the `.command` clear; the
`lastCase` realignment that keeps a reconciled completion silent) had no assertion, because every test
of them checked what *was* delivered, never what must *not* be. Likewise the hygiene sweeps matched one
syntactic shape (`[index]`, `waitUntil*`) rather than the class (any trap; any unbounded wait).
**Round 10's addition to the rule**: for every effect a code path owes, name the test that fails when
the effect is missing — including negative effects (nothing notifies, the token is gone) and the
boundary with the OS; and sweep a hygiene class by its failure mode, not its spelling.
