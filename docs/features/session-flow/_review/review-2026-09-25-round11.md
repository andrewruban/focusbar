# Review — session-flow — round 11 — 2026-09-25

**Verdict: CHANGES REQUESTED**

| | |
|---|---|
| Scope | `git diff a5f56084..HEAD` on `sdd/session-flow` at `c4f9110` — round 11, re-reviewing the whole feature diff after the round-10 fix pass (`9661ea3..c4f9110`, five commits: `cd4293f`, `f237ae2`, `cb16c41`, `3f45065`, `c4f9110`, each read individually) |
| Diff stat (whole feature) | 105 files, 12,602 insertions / 357 deletions (77 commits); round-10 fix pass 20 files, +616 / −89 |
| Reviewers | three clean-context `sdd:reviewer` passes (opus, run in parallel, independent of each other): (1) stage-1 §4 US + §5 AC end-to-end trace with per-finding verdicts on all 8 round-10 findings; (2) stage-2 quality/concurrency/conventions/privacy/doc-honesty; (3) test adequacy — **66 mutations executed in an isolated git worktree** with its own DerivedData and SwiftPM scratch path |
| Baseline read | `spec.md` §4/§5/§6/§6.1/§7/§8, `sad.md` (+ `target_surfaces: [desktop-app]`), all Accepted `adr/`, `data-model.md`, `migrations/`, `contracts/`, `tasks.json`, `tasks/tracker.md`, `CONTEXT.md` (and its pre-`c4f9110` text), `CLAUDE.md`, `docs/features/timer-core/contracts/public-api.md`, the round-10 record |
| Gate | `make vet && make test` → exit 0 (vet 2.6 s, test 32.4 s wall; main tree, stage-1 run). **FocusCore 89 tests / 16 suites · FocusData 63 / 12 · app bundle 495 / 75** — all green (app count read from the xcresult bundle, since `-quiet` hides the summary). 495 = 493 + 2 (`cb16c41`: `commandTransitionClearsTheCurrentToken(state:)`, `firstTickAfterReconcileIntoOvertimeIsSilent(path:)`); `cd4293f`, `f237ae2`, `3f45065`, `c4f9110` add none, matching each commit's gate line; no test removed (the only `@Test` changes are three `throws` additions and one display-name change) |
| Gate stability | **Clean-tree runs: app bundle 6/6 green** (stage-1 1/1; test-adequacy 5/5 incl. one cold build and one after all 66 mutants; 19.10–19.81 s test time), packages 3/3 green. No red to attribute — R4-F9's flake class quiet for a seventh round. Two xcresult runtime warnings in cases the round-10 pass did not touch (a QoS priority inversion in `CompositionPersistenceTests`' `wirePersistence … resyncContent` case; "Multiple Runtime Warnings" in the `SettingsView` preset-picker/duration-fields rendering case) — observed, not filed |
| NFR §6 | Not re-measured (no measured path changed in `9661ea3..c4f9110`); round-7 values stand. Notification delivery still honestly **unmeasured** |
| Isolation proof | Worktree at `c4f9110` in the session scratchpad; every mutant a literal single-match replacement under `timeout -s KILL 600`, restored with `git checkout --`, `git diff --quiet` checked before and after (67/67 runs "restore: clean" — 66 mutants + one re-run). One run invalidated by the Mac sleeping mid-run (1319 s wall, pmset Idle/Maintenance Sleep) and re-run under `caffeinate` (177 s). Worktree porcelain empty and `git diff HEAD --exit-code` 0 before `git worktree remove`; main tree porcelain empty at `c4f9110`. `com.focusbar.app` defaults export `cmp`-identical before/after; the 9 `default.store*` files under `~/Library` identical; the app's container store unchanged in size and mtime. The pre-existing locked worktree at `270d284` left untouched |

## Trace summary

**No user story and no acceptance criterion has dropped out of the artifact chain — the eleventh
consecutive intact round.** All 7 §4 user stories have ≥1 AC and ≥1 `sad.md` §6 flow; all 16 §5 ACs
(AC-01…AC-15 incl. AC-07b) appear in `tasks.json`, reach production code, and all 16 tasks are `done`.
UI ACs reach ui tasks with view/hosted tests (T9 AC-01–04, T10 AC-12/13, T11 AC-05, T12 AC-10/11). No AC
is marked `added-by-fix`. The round-10 pass changed no `tasks.json`, `tasks/`, `data-model.md`, ADR or
migration.

**Every round-10 test gap is closed; four AC outcomes one step sideways were never pinned, and one
pre-existing AC-09 window was found by reading.** The popover's name during overtime (R11-F1) and its
rendered text (R11-F2), the per-action routing through the delegate entry (R11-F3), and the
never-asked notification status (R11-F4) each survive a single-token mutant. Current behaviour is
correct at each site — these are unpinned, not broken. R11-F5 is a live behaviour gap: the staleness
token outlives the state change by the length of the store write.

## Round-10 per-finding verdicts

| # | Verdict | Evidence |
|---|---|---|
| R10-F1 | **CLOSED-WITH-NEW-DEFECT** (doc — R11-F6; test — R11-F3) | `receiveTappedAction(notificationID:actionIdentifier:completion:)` is `nonisolated` and holds the main-actor hop, the `handleTappedAction` dispatch and `completion()`; the delegate only forwards. `wireNotificationAndSoundWiresBothObserversTheControllerAndTheMuteStore` enters through `try #require(fakeCenter.delegate as? NotificationManager)` with a bounded `awaitCallback`. TAP-dispatch, TAP-paramSwap, TAP-completion, TAP-skipHop, TAP-wrongAction all RED. The debt text understates what is untested (R11-F6); the granted "tapped `startNext`" became a tapped Finish without a record, and TAP-hardFinish survives (R11-F3) |
| R10-F2 | **CLOSED** | RUN-noclear and RUN-clearTimerOnly RED at `tappingStaleNotificationIsANoOp` and `commandTransitionClearsTheCurrentToken(state:)` ×4; CLR-uncond and CLR-offByOne RED |
| R10-F3 | **CLOSED** | W-lastCase RED at `firstTickAfterReconcileIntoOvertimeIsSilent(.wake)`; R-lastCase RED at `(.relaunch)`; wrong-value forms (W-/R-lastCase-wrong) RED; W-/R-reconcileFlag RED. Sibling sweep: `restore()`'s other three `lastCase` assignments (fresh install, `userCommandGeneration > 0`, load-failure `catch`) are **equivalent** — no reconcile runs on those branches, so `attach(to:)`'s `onStateChange` closure has already set `lastCase` to the controller's case (R-lastCase-fresh/-cmd/-unreadable GREEN, not filed) |
| R10-F4 | **CLOSED** | No `try!`, `as!` or `fatalError` in any test target; every listed site and every sweep hit uses `try #require` in a `throws` function. MENU-key RED in 4 tests, NOTICE-offer RED in 8, both with the full 495/75 summary and no crash. The remaining `!`s (`SettingsViewTests`' `toggleCheckboxes.first!`/`.last!`) sit behind `try #require(buttons.count == 5)`; `flushing: Task<Void, Never>!` is assigned synchronously inside `awaitCallback`'s `start` |
| R10-F5 | **CLOSED** | All five `terminate` / `handleShouldTerminate` waits and both `onDrainBegan` waits go through `BoundedCallbackWait.awaitCallback` + `try #require`. AWT-noTimeout RED in 38 s wall with the full summary and no host restart (round 10: 171 s, two restarts). BCW-zero, BCW-noResume, BCW-sentinelTrue RED; BCW-neverTimeout (the helper disabled) reproduces round 10's two-restart shape — the helper is what bounds the hang. Remaining `withCheckedContinuation` uses are fakes' holds, not test waits |
| R10-F6 | **PARTIALLY CLOSED** (R11-F7) | (a)–(e) each match the granted text and the code. One place quoting (c)'s retired framing was missed |
| R10-F7 | **CLOSED** | All six `CONTEXT.md` entries match the pre-`c4f9110` Ukrainian entry by entry, NOT clauses included; term names unchanged |
| R10-F8 | **CLOSED** | FPM-commitErr RED at `validIssuesStart`, which now commits `"abc"`, requires an error, then commits validly and expects it cleared |

There was no R10-F9. **6 closed, 1 closed-with-new-defect, 1 partially closed, 0 not closed.**

## Findings and resolutions

All 8 findings resolved with the user (Andrii R) via `AskUserQuestion`, 2026-09-25, in one grouped call
of three questions. **All resolved "Fix now"; none deferred, none dismissed.** Citations are by symbol
per `CLAUDE.md`. Reviewer cross-references: S1 = stage-1, S2 = stage-2, T = test adequacy.

### Group A — Stage-1 test gaps: AC outcomes no test fails on (blocking)

Each is correct in the code at `c4f9110`; each would ship broken with the gate green under the named
executed mutant.

- **[R11-F1] The popover's task name during overtime is pinned by nothing.** (T.)
  `SessionController.refresh(emitting:origin:consultsAutoStart:)`'s `displayedIntent` assignment keeps
  the name for `newCase == .overtime`, as `displayedIntent`'s own doc and `ControlsView` commit to.
  **Executed:** SC-noOvertimeIntent (drop `newCase == .overtime`) → full bundle green. The
  overtime-adjacent intent tests cover pause only (`displayedIntentRendersWhilePaused`), and
  `SessionControllerIntentInheritanceTests` defaults `overtimeEnabled: false`. Regression consequence:
  with overtime on (the production default) the name vanishes at the planned length for the rest of
  the session. AC-01 ("for the session's duration"), AC-14. **Fix now:** in
  `SessionControllerIntentInheritanceTests`, with `overtimeEnabled: true`, start a titled focus, advance
  past its length, `tick()`, `try #require` `.overtime`, `#expect(controller.displayedIntent == title)`;
  cover an inherited (chained) name too.

- **[R11-F2] The popover's name text is checked by height only; a blank name passes.** (T.)
  `ControlsView.body`'s `Text(displayedIntent)` branch. **Executed:** CV-noIntentText
  (`Text(displayedIntent)` → `Text("")`) → green. `PopoverViewDisplayedIntentTests.displayedIntentRendersWhenPresent`
  / `…WhilePaused` compare `fittingSize.height`, and an empty `.headline` `Text` keeps its line height.
  Same measurement limit as the recorded R5-F3 debt, but this site is recorded nowhere. AC-01. **Fix
  now:** render two `PopoverView`s whose controllers carry different intents of equal length and
  compare `cacheDisplay(in:to:)` bitmaps, expecting a difference (and a same-intent pair expecting
  none, so the comparison is not vacuous). If that cannot be made reliable headless, record this site in
  `sad.md` §11 beside R5-F3, citing this record — the fallback is part of the resolution, not a new
  decision.

- **[R11-F3] The delegate-entry tap is tested for Finish only; R10-F1's "tapped `startNext`" became
  Finish without a record.** (T, S1.) `NotificationManager.receiveTappedAction(notificationID:actionIdentifier:completion:)`.
  **Executed:** TAP-hardFinish (forward the Finish identifier constant instead of `actionIdentifier`)
  → green; TAP-wrongAction (the `startNext` constant) → RED, so only the one tested value survives.
  Regression consequence: "Start Break" / "Start Next" would call `finishOvertime()` from
  `.awaitingNext`, which the engine rejects, and "Convert to Break" would finish instead. R10-F1's and
  R9-F1's granted fixes both named a tapped `startNext`; `f237ae2` taps Finish and neither the commit
  nor the round-10 record notes it. AC-07, AC-09. **Fix now:** parameterize the delegate-entry tap in
  `SessionFlowIntegrationTests` over (overtime, Convert → `.breakRunning`), (overtime, Finish →
  `.awaitingNext`), (`.awaitingNext(.shortBreak)`, startNext → `.breakRunning`), each through
  `fakeCenter.delegate as? NotificationManager` and each requiring the completion call.

### Group B — Stage-2 (non-blocking by stage, resolved Fix now)

- **[R11-F4] The declined-permission notice is tested for `.authorized` and `.denied` only.** (T.)
  `NotificationSoundSettingsModel.isNotificationPermissionDeclined` is `== .denied`. **Executed:**
  NSSM-declinedNotAuth (`!= .authorized`) → green; `authorizedReportsNoDeclinedNotice` /
  `deniedIsVisiblyStated` never exercise another status. Regression consequence: on every fresh install,
  before AC-10's first prompt (`.notDetermined`), Settings would say "Notifications are off. Enable them
  in System Settings › Notifications › FocusBar." — nothing was declined, and System Settings has no
  FocusBar entry yet. AC-10. **Fix now:** parameterize `authorizedReportsNoDeclinedNotice` over
  `[.authorized, .notDetermined, .provisional]`, expecting `false`.

- **[R11-F5] A stale tap is accepted until the new transition's store write lands.** (S2; pre-existing
  — `f237ae2` only moved the hop.) `NotificationManager.handleTappedAction` checks only
  `currentActionableNotificationID`, which `clearStaleTokenIfCurrent` clears inside `run(_:generation:)`'s
  `Task`; `SessionPersistenceCoordinator.attach(to:)` fans out to observers only after
  `await previous?.value` and `performTransitionWrite` — a chain with no timeout. `controller.state`
  changes synchronously, so while a write is in flight the old token still matches and
  `receiveTappedAction`'s hop dispatches against the new state. `tappingStaleNotificationIsANoOp` shows
  the window itself: after `controller.cancel()` it must `eventually`-wait for the token to clear.
  Example (traced by reading): A's "Start Break" is showing → the Engineer cancels, starts focus B and
  ends it early from the popover (→ `.awaitingNext(.shortBreak)`) → taps A's button before the chain
  drains → B's break starts. Milliseconds with a healthy local store; unbounded with a slow or stuck
  write. `sad.md` §6 Flow 2 says "Compare session A's id against the current session", which is not
  what the code does. AC-09. **Fix now:** invalidate the token synchronously at the state change (the
  coordinator's `onStateChange`, before the write is chained) or bind the token to the segment/state it
  was armed for and check it against `controller.state` at tap time — whichever keeps the
  generation-ordering guarantees R4-F13/F8 established; add a test that taps between `controller.cancel()`
  and the drain with a held write (`DelayedSessionStoring`'s `writeDelay`) and expects no command; then
  align `sad.md` §6 Flow 2 with the mechanism actually shipped (in the doc batch).

### Group C — Doc honesty and record (final batch)

- **[R11-F6] The R10-F1 debt is written narrower than the untested code, and `sad.md`'s entry
  contradicts itself — the seventh consecutive round in which a fix pass left a doc asserting what the
  code disproves.** (S1, T.)
  - `sad.md` §11, "The `didReceive` delegate callback's reading of the response is run by no test":
    "Everything after the read is: the delegate forwards … to `receiveTappedAction(…)` … — entered …
    by `…WiresBothObserversTheControllerAndTheMuteStore`" lists the forward as covered; two sentences
    later "dropping the forward … would leave every notification button dead with the gate green".
  - `NotificationManager.receiveTappedAction`'s doc and `spec.md` §8's matching entry say only the
    delegate's "own reading" of the two properties is untested; the forward call is untested too
    (TAP-delegateNoForward, TAP-delegateSwap green — expected under the accepted debt).
  - `userNotificationCenter(_:willPresent:withCompletionHandler:)` has the same shape
    (WP-willPresentEmpty green; `UNNotification` has no public initializer) and is named in no debt
    entry, only in `presentationOptionsWhileAppIsActive`'s doc.
  **Fix now:** in all three places state the residual as "the delegate method's one statement —
  reading `response.notification.request.identifier` / `response.actionIdentifier` and forwarding them
  to `receiveTappedAction` — runs in no test; deleting that call or swapping the two arguments is
  uncaught"; say the test covers `receiveTappedAction` onward, reached through
  `fakeCenter.delegate as? NotificationManager`; name `willPresent`'s forward in the same §11 entry.

- **[R11-F7] One place quoting R10-F6(c)'s retired framing was missed.** (S1.)
  `SoundPlayerTests.soundToPlayIsNilForEveryCommand`'s doc: "`observe` decides through this pure
  function and hands its `Task` only the resulting sound". AC-11. **Fix now:** "`observe`'s `guard` on
  this pure function returns before any `Task` exists for a `.command` event."

- **[R11-F8] Two round-10 commit trailers name the wrong AC.** (S1.) Corrected here, **history not
  rewritten**: `3f45065`'s `SDD-AC: AC-01` — `validIssuesStart` tests `FocusPickerModel.commit`'s
  duration-validation error clearing, menu-bar-mvp's inline AC-03 guard, not session-flow AC-01;
  `cd4293f`'s `SDD-AC: AC-13` — the terminate-reply and `onDrainBegan` waits cover session-persistence /
  settings-presets exit behaviour, not AC-13 (a note survives a re-reconcile), and session-flow
  `spec.md` §6 has no exit-bound row; the round-10 record's "AC-13 (spec §6 exit bound)" for R10-F5 was
  the source and is wrong in the same way. No fix commit owed.

  **Fix now** (F6, F7), as one batch **strictly after the last code batch**, per `CLAUDE.md`: re-read
  every comment in each touched symbol, grep for every file quoting each claim (incl. the R10-F1 debt
  text wherever it is quoted, and any doc that restates `sad.md` §6 Flow 2's staleness check after
  R11-F5 changes it), state only what a named test or compile error backs.

### Deferred (carried forward in `spec.md` §8, owner Andrii R)

- **[R2-F16]** `NotePromptModel.refresh()`'s per-session actor round-trip — unchanged.
- **Focus-picker start-button binding** (R9-F9 residual) — `sad.md` §11 / spec §8, confirmed in round 10.
- **The `didReceive` delegate's property reads and forward** (R10-F1 residual) — `sad.md` §11 / spec §8,
  accepted in round 10; wording to be corrected under R11-F6.

### Observed, not filed

- **TAP-delegateNoForward, TAP-delegateSwap** → green: exactly the accepted R10-F1 debt.
- **WP-willPresentEmpty** → green: same class; folded into R11-F6's wording fix.
- **TAP-completionTwice** → green: `awaitCallback` ignores repeat calls by design; a doubled OS completion
  has no in-app effect. **TAP-completionFirst** → green: the app stays running, so completion order has
  no consequence.
- **CLR-afterPerm** → green: the only added wait is the first-per-process `requestAuthorization`; the
  only stale tap possible in that window is `startNext` from `.focus`, which the engine rejects. (R11-F5's
  fix removes this window along with the write window.)
- **HLC-assignStale** → green, equivalent: the preceding `if isActionable, !isCurrentGeneration` already
  clears `isActionable`.
- **R-lastCase-fresh / -cmd / -unreadable** → green, equivalent (see R10-F3's verdict).
- **NM-authProvisional** → green: the app never requests provisional authorization; the OS refuses `add`
  at `.notDetermined`.
- **NM-tapNoClear** → green: the tapped command's own `.command` fan-out clears the token.
- **SP-noPlay** → green: the real `NSSound` adapter; untestable without audio; sound names asserted in
  `SoundPlayerTests`.
- **NPM-resolvedDefault** → green: `NotePromptModel.refresh`'s "treat as resolved when the resolution
  read fails" default is neither specified nor documented. A candidate spec question, not a finding.
- **W-enrichGateEmitted** → compile error.
- Round-10 "do not re-litigate" mutants (M11-bypass, WP-nsmCenter, W-emittedTitle, W-lastAttempted,
  W-resetFail) not re-run.
- R10-F1's test taps Finish rather than the granted `startNext`; the stage-1 reviewer judged coverage
  equivalent, the test-adequacy reviewer found TAP-hardFinish — filed as R11-F3.

## Verified clean / genuinely fixed (do not re-litigate in round 12)

- **66 mutations executed**: 46 RED, 1 compile error, 1 hang by design (BCW-neverTimeout — the helper
  disabled), 18 GREEN (SC-noOvertimeIntent, CV-noIntentText, TAP-hardFinish, NSSM-declinedNotAuth →
  filed; 14 observed above). Every round-10 GREEN or crashing mutant is now RED with the full summary.
- **Delegate-entry concurrency** (`f237ae2`): `receiveTappedAction` captures only two `String`s, a
  `@Sendable` completion and `[weak self]` of a `@MainActor` class; the completion is called exactly once
  on every path (self gone, stale token, unknown action), on the main actor, after `handleTappedAction`
  ran synchronously; the doc's "hop, dispatch, then call the completion handler" matches the code.
  ADR-0001/0003 honoured.
- **`BoundedCallbackWait.awaitCallback` / `OneShotResume`**: `settle` nils the continuation before
  resuming (no double resume); the timer always settles (no leak); the timer is armed before `start`, so
  a synchronous callback still cancels it; a late fire is ignored; the 5 s bound and `Bool` /
  `try #require` contract are stated honestly.
- **Round-10 doc sweep (`c4f9110`)** (a)–(e) each true against the code; no leftover "NoOp default",
  "same shape" or "delayed leak would outrun" claims in `App/`, `sad.md` or `spec.md`; user docs
  (`docs/user-guide/notifications.md`, `docs/troubleshooting/notifications.md`) agree with the code; no
  line-number citation added in `9661ea3..HEAD` outside `_review/`.
- **Architecture boundaries hold**: nothing under `Packages/` or `project.yml` changed in the fix pass;
  `Packages/FocusCore/Sources` imports `Foundation` only; `import SwiftData` in the app only in
  `FocusBarApp.swift`; every production store write goes through `SessionPersistenceCoordinator`; no
  `.xcodeproj` in git; the new `Support/` file is picked up by the test target's source path.
- **Privacy §6.1 clean**: no logging, network, `UserDefaults` or default-store use added; no notification
  or action identifiers logged; defaults domain and stores byte-identical across all 66 mutations.

## Resolution

All findings resolved via `AskUserQuestion` (Andrii R, 2026-09-25), one grouped call of three questions:
**R11-F1/F2/F3/F4 "Fix all now"** (F2 by bitmap comparison, with the §11 entry beside R5-F3 as the
recorded fallback); **R11-F5 "Fix now"**; **R11-F6/F7 "Fix last; F8 in the record"**. **None deferred,
none dismissed.**

## Gate

**CHANGES REQUESTED** — all findings return to `implement`. Order (the doc batch must be last):

1. **R11-F5** — the behaviour change first, so every later test runs against the final token mechanism;
   its test taps with a held write.
2. **R11-F3** — the delegate-entry tap parameterized over all three actions (after F5, since both touch
   the tap path).
3. **R11-F1, R11-F4** — the overtime-name and never-asked-status tests, each failing under its mutant
   (SC-noOvertimeIntent, NSSM-declinedNotAuth).
4. **R11-F2** — the bitmap test, or its §11 fallback entry (which then lands in the doc batch).
5. **R11-F6, R11-F7** — the artifact sweep, **after** everything above, incl. `sad.md` §6 Flow 2's
   wording for whatever R11-F5 ships, with the quoting-file grep.

Re-review the changed surface afterward — **round 12**, filed as `review-<date>-round12.md`.

The positive signal, with its evidence: **the gate is stable for a seventh round** (6/6 app, 3/3
package clean runs); **the artifact chain is intact for an eleventh**; every round-10 mutant that
survived or crashed now fails cleanly with its summary intact, and a disabled `BoundedCallbackWait`
reproduces the round-10 hang — the helper is load-bearing.

The pattern, stated precisely. **Round 10's rule — "name the test that fails when the effect is
missing" — was applied to the effects round 10 listed, and the survivors are the values next to them.**
Each surviving mutant hard-codes or drops the *one case no test varies*: the overtime case beside the
paused one, a blank string where only height is measured, Finish where only Finish is tapped,
`.notDetermined` where only the two poles are checked. **Round 11's addition to the rule**: when a test
pins an effect, vary the input across every case the production condition distinguishes (each
`TimerStateCase` the branch names, each action identifier, each authorization status) and assert the
content, not a proxy for it; and when a guard is a token, check what it is compared *against* at the
moment of use, not only when it is cleared.
