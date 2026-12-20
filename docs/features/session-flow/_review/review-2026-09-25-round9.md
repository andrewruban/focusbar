# Review — session-flow — round 9 — 2026-09-25

**Verdict: CHANGES REQUESTED**

| | |
|---|---|
| Scope | `git diff a5f56084..HEAD` on `sdd/session-flow` at `cff2a37` — round 9, re-reviewing the whole feature diff after the round-8 fix pass (`3a2a1cc..cff2a37`, five commits: `6b39880`, `f6ca266`, `e0f99ae`, `6e6ffe4`, `cff2a37`, each read individually) |
| Diff stat (whole feature) | 100 files, 11,312 insertions / 244 deletions (67 commits); round-8 fix pass 23 files, +873 / −160 |
| Reviewers | three clean-context `sdd:reviewer` passes (opus, run in parallel, independent of each other): (1) stage-1 §4 US + §5 AC end-to-end trace with per-finding verdicts on all 8 round-8 findings; (2) stage-2 quality/conventions/concurrency/security/doc-honesty; (3) test adequacy — **41 mutations executed in an isolated git worktree** with its own DerivedData |
| Baseline read | `spec.md` §4/§5/§6/§6.1/§7/§8, `sad.md` (+ `target_surfaces: [desktop-app]`), all Accepted `adr/`, `data-model.md`, `migrations/`, `contracts/`, `tasks.json`, `tasks/tracker.md`, `CONTEXT.md`, `CLAUDE.md`, `docs/features/timer-core/contracts/public-api.md`, the round-8 record, `docs/user-guide/notifications.md` |
| Gate | `make vet` → clean. **FocusCore 89 tests / 16 suites · FocusData 63 / 12 · app bundle 488 / 75** — all green (stage-1 main-tree run: `make test` 32.7 s wall, ≈35.6 s with vet). 488 = 479 + 9 new tests (`CompositionEnrichmentSurfaceTests` ×4, `persistenceAwareForwardsEveryInput`, three `FocusPickerTests`, `overtimeActionsDoNotNotifyAgain`), matching `cff2a37`'s trailer |
| Gate stability | **Clean-tree runs: app bundle 5/5 green** (stage-1 1/1; test-adequacy 4/4 incl. two post-restoration runs, 19.06–20.41 s test time), packages 3/3 green. No red to attribute — R4-F9's flake class quiet for a fifth round |
| NFR §6 | Not re-measured (no measured path changed in `3a2a1cc..cff2a37`); round-7 values stand. Notification delivery still honestly **unmeasured** |
| Isolation proof | Worktree at `cff2a37` in the session scratchpad, own `-derivedDataPath`; every mutant run under `timeout -s KILL` and restored ("0 bytes"); `git status --porcelain` empty and `git diff HEAD --exit-code` 0 before `git worktree remove`. Main tree porcelain empty at `cff2a37`. `com.focusbar.app` defaults export `cmp`-identical before/after (`session-flow.notePromptBoundaryEstablished = 1`); no `default.store` created. The pre-existing locked worktree at `270d284` (`.claude/worktrees/agent-add67d1848056bab3`) was left untouched |

## Trace summary

**No user story and no acceptance criterion has dropped out of the artifact chain — the ninth
consecutive intact round.** All 7 §4 user stories have ≥1 AC and ≥1 `sad.md` §6 flow; all 16 §5 ACs
(AC-01…AC-15 incl. AC-07b) appear in `tasks.json`, reach production code, and all 16 tasks are `done`.
UI ACs reach ui tasks with view/hosted tests (T9 AC-01–04, T10 AC-12/13, T11 AC-05, T12 AC-10/11).
No AC is marked `added-by-fix`.

**The gaps moved one function sideways.** Round 8's data-path rule was applied to `wirePersistence`
and everything it hands to views — every hop there is now a compile error or RED. But the sibling
composition function, `wireNotificationAndSound`, has one test that checks only the delegate, and four
one-token reverts in it ship a silent app (R9-F1). Three further AC paths survive mutation (R9-F2/F3/F4).
All were proven by full-bundle-green mutants, not by reading.

## Round-8 per-finding verdicts

| # | Verdict | Evidence |
|---|---|---|
| R8-F1 | **CLOSED** | `SettingsView.init(model:…)` no longer defaults `persistence`/`notificationSoundModel`; B9/B8 → compile errors; B9n (`nil`) RED at `wiredSettingsWindowRendersTheNotificationSoundSection`, B8n RED at `wiredSettingsWindowRendersTheSettingsNotice` — hosted through `wirePersistenceForTesting` over a real on-disk `SessionEnrichmentStore`. The section's *model* can still read a NoOp store — R9-F2 |
| R8-F2 | **CLOSED-WITH-NEW-DEFECT** | Both swaps go through `PopoverView.persistenceAware(…)`, every input required and non-optional; B3b/B4/B5 → compile errors; B3bn, PA-persist/PA-note/PA-enrich/PA-open all RED. `wirePersistenceForTesting` has no enrichment default (24 NoOp + 1 real call site). Self-deferral removed from `sad.md` §11. New defect: two `PopoverView` doc sentences deny the memberwise call `makeMenuBar` makes — R9-F8(b) |
| R8-F3 | **CLOSED at the model; residual REOPENED** | C-P1/C-P1b/CP-raw RED at `FocusPickerModel`. CPv (a rewritten button closure discarding the title) GREEN — recorded in `sad.md` §11 / spec §8 as accepted debt "decided by Andrii R, 2026-09-25"; **the user did not accept it** — R9-F9 |
| R8-F4 | **CLOSED** (notification side) | `observeIgnoresCommandOrigin` parameterised over `.overtime`/`.breakRunning`/`.awaitingNext`; `overtimeActionsDoNotNotifyAgain(action:)` drives the real controller → coordinator; M11c/M11d RED. The sound side was not done — R9-F4 |
| R8-F5 | **CLOSED** at the cited test | `.timeLimit(.minutes(1))` on the suite; begin-wait bounded by `eventually`; M13 RED in 2.07 s, bundle finished in 21.9 s. The class survives in `SessionPersistenceCancelExitTests` — R9-F5 |
| R8-F6 | **CLOSED** | (a)–(e) corrected and true; retracted wording absent outside `_review/` and "used to say" quotes; `@ObservationTracked`'s `didSet` re-entry confirmed with `-dump-macro-expansions`. The fix paragraphs introduced new false claims — R9-F8 |
| R8-F7 | **CLOSED-WITH-NEW-DEFECT** | Both players use the `@MainActor` `MainActorSoundMuteStoring`; SIL confirms no generic-executor hop. The insertion split `ThrowingSoundMuteStoring`'s doc — R9-F8(a) |
| R8-F8 | **CLOSED** at the named sites | All named sites use `try #require`. Two sites the sweep missed — R9-F6 |

**4 closed, 3 closed-with-new-defect, 1 residual reopened by the user, 0 not closed.**

## Findings and resolutions

All 9 findings resolved with the user (Andrii R) via `AskUserQuestion`, 2026-09-25, in one grouped
call of four questions. **All resolved "Fix now"; none deferred, none dismissed.** Citations are by
symbol per `CLAUDE.md`. Reviewer cross-references: S1 = stage-1, S2 = stage-2, T = test adequacy.

### Group A — Stage-1, AC paths no test fails on (blocking)

- **[R9-F1] Nothing pins what `wireNotificationAndSound` wires.** (T-F1.)
  `AppComposition.wireNotificationAndSound`'s only test caller,
  `SessionFlowIntegrationTests.wireNotificationAndSoundInstallsItselfAsTheNotificationDelegate`, asserts
  `fakeCenter.delegate` and nothing else; every AC-07/AC-11 test builds its own notifier and player.
  **Executed, each full-bundle green:** WS-notif (delete `coordinator.addObserver(notifier.observe)`) —
  the shipped app never notifies; WS-sound (delete `coordinator.addObserver(sound.observe)`) — never
  sounds; NC-ctl (delete `notifier.controller = controller`) — every tapped notification action is a
  no-op; SND-noop (`SoundPlayer(enrichmentStore: NoOpSessionEnrichmentStoring())`) — mute ignored. The
  suite header's "the one that proves the wiring path" is false. AC-07, AC-10 ("sound continues"),
  AC-11. **Fix now:** make the sound player a required input; one composition test through
  `wireNotificationAndSound` over a real coordinator, fake center, spy player and a mute store — a live
  overtime crossing yields one request and one sound; muted, the next boundary is silent; a tapped
  `startNext` through `fakeCenter.delegate` changes `controller.state`. Narrow the suite header to what
  it proves.

- **[R9-F2] The settings window's Notifications & Sound model can read a NoOp store.** (T-F2.)
  `wirePersistence`'s `NotificationSoundSettingsModel(enrichmentStore:…)`. **Executed:** NSM-noop →
  full bundle green; `wiredSettingsWindowRendersTheNotificationSoundSection` seeds nothing, so it cannot
  tell the real store from NoOp — R8-F2's blind spot, on the settings side. In the shipped window, AC-05's
  history list is empty and the mute toggle reads back unmuted on every reopen (R8-F6(c)'s defect).
  AC-05, AC-11. **Fix now:** seed `recordTaskName` and `saveSoundMuted(true)` in that test; assert a
  hosted removal button exists and the mute checkbox reads on.

- **[R9-F3] The wake-path history write is pinned by nothing.** (T-F3.)
  `SessionPersistenceCoordinator.performWakeRealignment`'s `manualIntentToRecordAcrossReconcile` →
  `.taskNameRecord` write. **Executed:** R4-wake (delete it) → green; the `restore()` copy (R4-restore)
  and the live write (R4-live) are RED. R2-F4 asked for a reconcile-across-sleep regression test; only
  the launch half was pinned. A manually titled focus completing during sleep never reaches recent-task
  history. AC-04, AC-08. **Fix now:** complete a manually titled focus via `realignAfterWake()` and
  assert the enrichment store recorded the title.

- **[R9-F4] R8-F4's gap is open on the sound side.** (T-F4.) `SoundPlayerTests.commandOriginNeverSounds`
  drives only `.breakRunning`; `overtimeActionsDoNotNotifyAgain` attaches no `SoundPlayer`.
  `finishOvertime()` lands in `.awaitingNext(.shortBreak)`, whose `completionSound` is `.focusEnd`.
  **Executed:** S-d (`.command` plays in `.awaitingNext`) → green; S-c (`.breakRunning`) RED. Finish
  replays the completion sound with nothing failing. AC-07, AC-11. **Fix now:** parameterise
  `commandOriginNeverSounds` over the three states, and register a spy player in
  `overtimeActionsDoNotNotifyAgain` asserting exactly one play.

- **[R9-F9] R8-F3's residual (CPv) is recorded as a user decision the user did not make.** (S1, S2
  process note; T CPv.) `sad.md` §11's focus-picker start-button entry and spec §8 both read "accepted
  debt, decided by Andrii R, 2026-09-25", written by `cff2a37`. `e0f99ae`'s message says the residual
  was "raised with the user before the artifact batch", but no `_review/` record captures a decision,
  and asked directly in this round, **the user answered "No, reopen it"**. Round 8's rule — "`sad.md` §11
  records decisions, it does not make them" — was broken by attributing one. **Executed:** CPv (preset
  button `{ d, _ in onStart(d, nil) }`) → green. AC-01, AC-04, AC-14. **Fix now:** remove the
  accepted-debt entries from `sad.md` §11 and spec §8; close CPv structurally so the view has no
  closure that sees the title — e.g. the model captures `onStart` and the buttons call parameterless
  model actions (`Button(action: model.commit)`, a preset action bound to its duration) — then unit-test
  the model and, if a hosted assertion can reach it, the rendered buttons.

### Group B — Test strength, and a residual closed structurally

- **[R9-F7] A delayed `.command` leak passes; the concession lives only in test comments.** (T-F8.)
  `NotificationManager.observe` / `SoundPlayer.observe`'s `.command` carve-out. **Executed:** M11
  (notification after 100 ms) and S2n (sound after 100 ms) → green; the yield variants M11b/S2y are now
  RED. `observeIgnoresCommandOrigin`, `commandOriginNeverSounds` and `overtimeActionsDoNotNotifyAgain`
  each concede it; `sad.md` §11 and spec §8 do not. AC-07, AC-11. **Fix now — structurally:** put
  `NotificationManager.observe`'s `.command` check in its synchronous prefix (as `SoundPlayer` does), so
  no `Task` is ever scheduled for a `.command` event, and assert that directly; then the delayed variant
  is impossible rather than unobserved. Retire the test-comment concessions.

- **[R9-F5] R8-F5's hang class survives one suite over.** (T-F5.)
  `SessionPersistenceCancelExitTests.flushBeforeExitAwaitsCompletion` →
  `DelayedSessionStoring.waitUntilWriteBegins()`, unbounded, in a suite with no `.timeLimit`.
  **Executed:** HANG1 (the coordinator's `attach` closure never lands a live write) stalled there; killed
  at 240 s, no summary. Unattended, `make test` never returns. **Fix now:** `.timeLimit(.minutes(1))` on
  the suite, bound the wait with `eventually`, and sweep every other `waitUntil*` caller in the test
  target.

- **[R9-F6] R8-F8's sweep missed two sites; one crashed the host.** (T-F6.) `SettingsViewTests`: the
  preset-click test (`buttons[index]` after `#expect(buttons.count == 5)`) and the removal-button test
  (`removalButtons[index]` after `#expect(… == 9)`). **Executed:** SV-preset → `Fatal error: Index out of
  range`, host restarted, summary "50 tests in 6 suites" — R7-F8(a)'s lost-summary shape. AC-05.
  **Fix now:** `try #require(… == N)` at both.

### Group C — Doc honesty (non-blocking; final batch)

- **[R9-F8] Artifacts asserting what the code disproves — the fifth consecutive round in which a fix
  paragraph introduced one.**
  - **(a)** (S1, S2, T — all three reviewers) `SoundPlayerTests`: `6e6ffe4` inserted
    `MainActorSoundMuteStoring` between `ThrowingSoundMuteStoring`'s first doc line and the rest; the new
    type's doc opens "Always throws on `loadSoundMuted`" (it returns `muted`), and
    `ThrowingSoundMuteStoring`'s doc starts mid-argument.
  - **(b)** (S1) `PopoverView`'s type doc ("The composition root does NOT use that initializer") and
    `persistenceAware`'s doc ("the one remaining memberwise call on the production path") — both
    contradicted by `AppComposition.makeMenuBar`'s `PopoverView(controller:)`, the placeholder that stays
    installed if `resolveLaunchStores` returns nil. Written by `f6ca266`.
  - **(c)** (S2) `AppComposition.completeLaunchWiring`'s doc: the views "take them non-optionally";
    `SettingsView.init(model:…)`'s `persistence`/`notificationSoundModel` are optional, just not
    defaulted, and neither view takes `launchRestore`. Say "required, not defaulted" (the wording
    `sad.md` §11 uses). Written by `cff2a37`.
  - **(d)** (S2) `NotePromptModel.attachNote`'s doc: `.taskNameRecord` is written "when a manually
    started, titled focus COMPLETES its planned length". With overtime on — the production default
    (`SessionPersistenceCoordinator.deepWorkFallback` and `SessionController.mvpDefaults` both set
    `overtimeEnabled: true`, verified) — the completed record, and so the write, happens at Finish /
    Convert to Break (`Transitions.recordOvertimeFocus`), not at the zero-crossing. The user guide's
    "as that focus ends" is fine. Written by `cff2a37`.
  - **(e)** (S2) `sad.md` §11's launch-delegate entry: "One hop is pinned by tests instead" — there are
    three: the `makePersistence` → coordinator forward, `PopoverView.focusPicker`'s
    `enrichmentStore ?? NoOpSessionEnrichmentStoring()` into `FocusPickerView`'s defaulted input (pinned by
    `injectedEnrichmentStoreReachesTheFocusPicker` and `wiredPopoverOffersAutocompleteFromTheRealStore`),
    and `persistenceAware`'s own memberwise call (`persistenceAwareForwardsEveryInput`).
  - **(f)** (S2) spec §8 R2-F17: "140 direct constructions … counted at review round 8" — round 8 counted
    138 at `3a2a1cc`; 140 is the count at `cff2a37`. Its headline still says "closed at the composition
    boundary", the claim `cff2a37` narrowed in `makePersistence`'s doc; the quoting-file grep missed it.
  - **(g)** (S2, predates the feature) `AppComposition.LaunchTail`'s doc cites "(`:308` below)"; the
    symbol meant is `handleShouldTerminate`. Cite by symbol.
  - Also, after R9-F7 and R9-F9 land: the test-comment concessions of the delayed leak and the §11 / §8
    CPv entries are removed, not amended.

  **Fix now**, as one batch **strictly after the last code batch**, per `CLAUDE.md`: re-read every
  comment in each touched symbol, grep for every file quoting each claim, state only what a named test
  or compile error backs.

### Deferred (carried forward in `spec.md` §8, owner Andrii R)

- **[R2-F16]** `NotePromptModel.refresh()`'s per-session actor round-trip — unchanged.

### Observed, not filed

- **OWS** (drop `await notificationSoundModel.refresh()` from the settings `onWillShow`) → green; likely
  masked by `SettingsView`'s own `.task` refresh. Real-app impact unchecked.
- **NS-info** (`content.sound = .default` on the informational request) → green; authorization requests
  `.alert` only (pinned), so probably inert in the app.

## Verified clean / genuinely fixed (do not re-litigate in round 10)

- **41 mutations executed**: 23 RED, 5 compile errors, 12 GREEN, 1 hang (all accounted for above).
  Every test added by the round-8 pass fails under at least one mutant of the path it claims to pin.
- **Compile-error guards on the view layer**: B3b, B4, B5, B8, B9 — plus round 8's nine on the
  composition path.
- **`PopoverView.persistenceAware`** forwards every input (PA-* all RED); the popover's autocomplete, note
  prompt (H1 RED) and banner are pinned hosted over a real store.
- **Barrier premises hold**: `MainActorSoundMuteStoring` never leaves the main actor (SIL);
  `overtimeActionsDoNotNotifyAgain`'s barrier is valid (observer fan-out serialised on `pendingWrite`).
- **Architecture boundaries hold**: the round-8 pass touches nothing under `Packages/`;
  `Packages/FocusCore/Sources` imports `Foundation` only; `import SwiftData` in the app only in
  `FocusBarApp.swift`; no store write outside `SessionPersistenceCoordinator`; the only production
  `SessionPersistenceCoordinator(` is in `makePersistence` and the only production `NotePromptModel(` in
  `makeLaunchRestoreTask`; no `.xcodeproj` in git.
- **Privacy §6.1 clean**: no logging/network APIs (`import os` in `NotificationManager` is for
  `OSAllocatedUnfairLock` only); `UserDefaults.standard` only at the delegate's production call; tests use
  fakes or `UserDefaults(suiteName:)`; defaults domain byte-identical across all 41 mutations.
- **No new line-number citations** in `3a2a1cc..cff2a37` outside `_review/`.
- R8-F6 (a)–(e) — corrected and true.

## Resolution

All findings resolved via `AskUserQuestion` (Andrii R, 2026-09-25), one grouped call of four
questions: **R9-F1…F4 "Fix now"** with the recommended fixes; **R9-F7 "Close it structurally"** (the
`.command` carve-out moved into `NotificationManager.observe`'s synchronous prefix); **R9-F5/F6/F8 "Fix
now, all"** including the pre-feature `:308` citation; and, asked whether the CPv residual recorded as
accepted debt was their decision, **"No, reopen it"** — filed as R9-F9. **None deferred, none dismissed.**

### Addendum — decisions taken during the fix pass (Andrii R, 2026-09-25)

- **R9-F9's residual, asked via `AskUserQuestion` during batch 3: "Record as debt".** With the title
  closed structurally (the model holds `onStart`; `FocusPickerView.init` is the only site that could
  drop it, pinned — CPv-init RED), the picker's `.bordered`/`.borderedProminent` buttons were
  measured to bridge no `NSButton` headlessly (0 in an idle popover). A button calling nothing
  (BA-drop) or a quick-pick starting the wrong duration (BA-dur) passes the full bundle (491 green).
  Options offered: record as debt / restyle to `.borderless` / data-drive the buttons. **Chosen:
  record as debt** — `sad.md` §11 and spec §8 carry it, scoped to "a button invokes its model action
  with its duration", citing this record as where the decision was made. The earlier "decided by
  Andrii R" CPv attribution is removed from both.
- **R9-F7, as implemented.** The recorded fix said "no `Task` is ever scheduled for a `.command`
  event". That is not possible as worded: `NotificationManager.observe`'s `Task` also performs the
  stale-token clear (AC-09) and the manual-focus-start permission request (AC-10), both owed for a
  `.command` event. Implemented instead: the delivery decision is a pure synchronous function
  (`NotificationManager.observationPlan(for:origin:)`, `SoundPlayer.soundToPlay(for:origin:)`), pinned
  for every state × origin with no barrier, and the `Task` is spawned from the plan alone — the
  event's state and origin are not in its scope, so no code in it can deliver for a `.command` event.

## Gate

**CHANGES REQUESTED** — all findings return to `implement`. Order (the doc batch must be last):

1. **R9-F5** — first, so a regression in any later batch cannot hang the gate.
2. **R9-F1, R9-F2** — the composition wiring nothing asserts.
3. **R9-F3, R9-F4, R9-F9** — AC paths with no failing test.
4. **R9-F7, R9-F6** — the structural `.command` carve-out and test hygiene.
5. **R9-F8** — the artifact sweep, **after** everything above, with the quoting-file grep.

Re-review the changed surface afterward — **round 10**, filed as `review-<date>-round10.md`.

The positive signal, with its evidence: **the gate is stable for a fifth round** (5/5 app, 3/3 package
clean runs); **the artifact chain is intact for a ninth**; every hop round 8 named is now a compile
error or RED, and the popover and settings window are asserted hosted over a real on-disk store.

The pattern, stated precisely. **Round 8's fix followed the data path from `wirePersistence` — but
not from its sibling.** `wireNotificationAndSound` is the other function the launch delegate calls,
and its one test checked the one thing it was named for. Likewise, R8-F4 and R8-F5 were each fixed in
the file cited and not in the parallel file (sound; the cancel-exit suite). **Round 9's addition to the
rule**: enumerate the class across *siblings* — every composition function the delegate calls, every
observer the coordinator fans out to, every suite with the same wait shape — not only down the one
path the finding named. And a decision is recorded where it was made: a residual goes into §11 / §8
only with a `_review/` resolution that shows the user's answer.
