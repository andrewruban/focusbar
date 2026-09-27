# Review — session-flow — round 8 — 2026-09-24

**Verdict: CHANGES REQUESTED**

| | |
|---|---|
| Scope | `git diff e9f07ab7..HEAD` on `sdd/session-flow` at `c3d909c` — round 8, re-reviewing the whole feature diff after the round-7 fix pass (`c73f320..c3d909c`, five commits: `95f9c5e`, `9f48158`, `1595980`, `da20eba`, `c3d909c`, each read individually) |
| Diff stat (whole feature) | 95 files, 10,555 insertions / 200 deletions (62 commits); round-7 fix pass 26 files, +1,066 / −409 |
| Reviewers | three clean-context `sdd:reviewer` passes (opus, run in parallel, independent of each other): (1) stage-1 §4 US + §5 AC end-to-end trace with per-finding verdicts on all 8 round-7 findings; (2) stage-2 quality/conventions/concurrency/security/doc-honesty; (3) test adequacy — **48 mutations executed in an isolated git worktree** with its own DerivedData |
| Baseline read | `spec.md` §4/§5/§6/§6.1/§7/§8, `sad.md` (+ `target_surfaces: [desktop-app]`), all Accepted `adr/`, `data-model.md`, `migrations/`, `contracts/`, `tasks.json`, `tasks/tracker.md`, `CONTEXT.md`, `CLAUDE.md`, `docs/features/timer-core/contracts/public-api.md`, the round-7 record, `docs/user-guide/notifications.md` |
| Gate | `make vet` → clean. **FocusCore 89 tests / 16 suites · FocusData 63 / 12 · app bundle 479 / 74** — all green (stage-1 reviewer's main-tree run: 37 s wall for vet + test). 479 = 476 − 1 deleted + 4 added by the round-7 pass, matching the commit trailers |
| Gate stability | **Clean-tree runs: app bundle 6/6 green** (stage-1 1/1; test-adequacy 5/5 incl. a post-mutation restoration run, 19.65–20.15 s test time), packages 4/4 green. No red to attribute — R4-F9's flake class quiet for a fourth round |
| NFR §6 | Not re-measured this round (no code on the measured paths changed in `c73f320..c3d909c` beyond default removal); round-7 values stand. Notification delivery still honestly **unmeasured** |
| Isolation proof | Worktree at `c3d909c`: `git status --porcelain` empty and `git diff HEAD` 0 bytes after the last mutation; worktree removed. Main tree porcelain empty at `c3d909c`. `com.focusbar.app` defaults domain byte-identical before and after (`session-flow.notePromptBoundaryEstablished = 1`); no `default.store` created. A pre-existing locked worktree at `c73f320` (`.claude/worktrees/agent-add67d1848056bab3`) was left untouched |

## Trace summary

**No user story and no acceptance criterion has dropped out of the artifact chain — the eighth
consecutive intact round.** All 7 §4 user stories have ≥1 AC and ≥1 `sad.md` §6 flow; all 16 §5 ACs
(AC-01…AC-15 incl. AC-07b) appear in `tasks.json`, reach production code, and all 16 tasks are `done`.
No AC is marked `added-by-fix`.

**The gaps are hops, not links.** Every hop R7-F1/F2 named is now a compile error (nine mutants). But
the same defaulted-input shape survives one layer up, in the SwiftUI views `wirePersistence` builds —
`SettingsView` (R8-F1) and `PopoverView` (R8-F2) — and AC-01's title can still be dropped one hop
above R7-F3 (R8-F3). AC-07's "no second notification" has no test for the two actions it names
(R8-F4). All four were proven by full-bundle-green mutants, not by reading.

## Round-7 per-finding verdicts

| # | Verdict | Evidence |
|---|---|---|
| R7-F1 | **CLOSED** (for the named parameters) | M3/M20/M3c/M3e → compile errors (`missing argument for parameter 'launchRestore'` / `'coordinator'` / `'enrichmentStore'`). `LaunchRestoreBoundaryOrderingTests.concurrentLaunchEstablishmentsEstablishTheBoundaryOnce` drives `completeLaunchWiring` over an unestablished `CountingNotePromptBoundaryStoring`; C-dup (a second `NotePromptModel`) RED at `establishmentWrites → 2 == 1`. The class continues at the view layer — R8-F1/F2 |
| R7-F2 | **PARTIALLY CLOSED** | M8/M8b/M8c, NPM-c/NPM-b, NSSM → all compile errors. `SessionPersistenceCoordinator.init`'s `enrichmentStore:`/`settingsStore:` defaults remain but are test-pinned (B1, B2 RED). Not closed: `SettingsView`'s and `PopoverView`'s defaults (R8-F1/F2), `wirePersistenceForTesting`'s NoOp default (R8-F2). R2-F17's §8 entry is closed but its residual text contradicts itself — R8-F6(e) |
| R7-F3 | **CLOSED** at the popover hop | B01 RED at `(controller.displayedIntent → nil) == "write the report"`. The picker hop above it is open — R8-F3 |
| R7-F4 | **CLOSED** | B07, B07d RED (`tappingConvertToBreakIssuesConvertToBreak`, `tappingFinishIssuesFinishOvertime`) |
| R7-F5 | **CLOSED-WITH-NEW-DEFECT** | Control-instance barrier in both tests; C-M11, C-S1 RED. The `SoundPlayer` version's stated premise ("a fake that never suspends") is false for its `actor` fake — R8-F7. The `NotificationManager` test exercises `.command` in `.overtime`, a state neither named command produces — R8-F4 |
| R7-F6 | **CLOSED-WITH-NEW-DEFECT** | M12 and C-M12d RED at `!commandWroteWhileTitleHeld` and the `writeLog` tail; the dead `restore()` branch is deleted (reasoning verified: the reconcile branch runs only at `userCommandGeneration == 0`, so `inheritedIntent` is `nil`). But the new test **hangs the gate** under M13 (R8-F5), and the sibling test's doc still describes the deleted branch in present tense — R8-F6(b) |
| R7-F7 | **CLOSED-WITH-NEW-DEFECT** | Items 1, 2, 4, 5, 6, 7, 8 corrected and true; the quoting-file grep is clean. The item-3 rewrite introduced a new false mechanism — R8-F6(a) |
| R7-F8 | **CLOSED** | M18 RED at `#require(buttons.first)` in both hosted-Skip tests, host not restarted, summary intact at 479. `realSessionStoreOffersTheOldestUnnotedFirst` opens an on-disk SchemaV3 store and requires `isDurable`. The barrier premise is written down. The class sweep across the test target was not done — R8-F8 |

**3 closed, 1 partially closed, 4 closed-with-new-defect, 0 not closed.**

## Findings and resolutions

All 8 findings resolved with the user (Andrii R) via `AskUserQuestion`, 2026-09-24, in one grouped
call of four questions. **All 8 resolved "Fix now"; none deferred, none dismissed.** Citations are by
symbol per `CLAUDE.md`. Reviewer cross-references: S1 = stage-1, S2 = stage-2, T = test adequacy.

### Group A — Stage-1, the defaulted-input class at the view layer (blocking)

- **[R8-F1] `SettingsView`'s production initialiser still defaults two inputs this feature relies on.**
  (S1-F1, S2-F8, T-F3 — all three reviewers.) `SettingsView.init(model:sessionController:storedRhythmAtLaunch:persistence:notificationSoundModel:)`
  declares `persistence: … = nil` and `notificationSoundModel: … = nil`; `SettingsView.body` renders
  `NotificationSoundSectionView` and `RecentTaskHistoryView` only inside `if let notificationSoundModel`.
  **Executed:** B9 (drop `notificationSoundModel:` from `wirePersistence`'s window-content closure) →
  full bundle green; the shipped Settings window loses AC-10's declined-permission guidance, AC-11's
  mute toggle and AC-05's history removal. B8 (drop `persistence:`) → green; the settings notice
  banner disappears. Why nothing fails: the only section test builds `SettingsView` by hand;
  `onWillShow` calls `notificationSoundModel.refresh()` directly, so that path stays alive when the
  view never receives the model. Not recorded anywhere; batch 1's commit message says "Every input on
  the production path is now required". `sad.md` §11's "What remains unobservable is the delegate's
  choice of WHICH function to call, not what it passes" is false while this stands. AC-05, AC-10,
  AC-11. **Fix now:** both parameters required on the production init (defaults only on the test
  convenience init); a hosted test through `wirePersistenceForTesting` that shows
  `settingsWindowController` over a real enrichment store and asserts the section is present.

- **[R8-F2] The `PopoverView` instance was deferred by the fix author, not by the user — and it is
  live.** (S1-F2, S2-F2, T-F4.) `PopoverView.notePrompt`, `.enrichmentStore` and `.persistence` are
  optional; the only production suppliers are `wirePersistence`'s two `setPopoverContent(PopoverView(…))`
  calls. **Executed:** B3b (drop `enrichmentStore:` from the final swap), B4 (`notePrompt:`), B5
  (`persistence:`) → each full-bundle green — AC-03 autocomplete, AC-12 note prompt, and the popover's
  notice banner vanish respectively (B5's consequence is missing from the §11 entry).
  `wirePersistenceInstallsTheWholeLaunchWiring` says it "installs the notice-aware popover" but
  asserts only `coordinator.pendingNotice`. **Process:** `sad.md` §11 records this as "not closed …
  outside what round 7 approved" with "Owner: Andrii R", but round 7's resolution was "none deferred"
  and there is no §8 entry or recorded decision — a fix author cannot defer a finding. Its
  justification ("means redesigning `PopoverView`'s initialisers") does not hold: a hosted test through
  `wirePersistenceForTesting` closes it. Separately, `wirePersistenceForTesting` re-adds
  `enrichmentStore: … = NoOpSessionEnrichmentStoring()`, omitted at all 24 call sites, so every
  composition test runs a note-prompt model that answers "resolved" for every session — contradicting
  its own doc ("runs production's shape") and `makePersistence`'s ("spelled out, at the call site"). Its
  `restoreTask:` branch also builds `NotePromptModel(...)` directly rather than through
  `makeLaunchRestoreTask`, so "the pieces it builds come from the SAME production constructors" is
  false there. AC-03, AC-10, AC-12. **Fix now:** make the inputs required on the path `wirePersistence`
  uses; drop the helper's NoOp default and pass it explicitly at the 24 sites; add a hosted test over a
  real enrichment store with an unnoted session asserting the note prompt and autocomplete appear;
  remove the self-deferral from `sad.md` §11.

### Group B — Stage-1, AC paths no test fails on (blocking)

- **[R8-F3] AC-01: the title can be dropped one hop above R7-F3.** (S1-F3, T-F5.)
  `FocusPickerView.body`'s three start actions each call `onStart($0, model.titleOrNil)`.
  **Executed:** C-P1 (all three → `nil`) and C-P1b (Start only) → full-bundle green. The buttons
  cannot be clicked headlessly, and `popoverStartActionCarriesTheTitle` injects the title itself. One
  token loses the focus name, recent-task recording (AC-04) and chained-intent inheritance (AC-14). The
  gap is conceded in test comments ("tracked honestly as an open residual") but recorded nowhere.
  AC-01, AC-04, AC-14. **Fix now:** move title supply into `FocusPickerModel` (`commit` /
  `startQuickPick` take a `(Duration, String?)` callback and pass `titleOrNil` themselves), so the view
  holds no title token; unit-test the model.

- **[R8-F4] AC-07: "no second notification" is untested for the two actions it names.** (T-F1.)
  `NotificationManagerTests.observeIgnoresCommandOrigin` sends a `.command` event in `.overtime`;
  `convertToBreak()` lands in `.breakRunning` and `finishOvertime()` in `.awaitingNext` (or
  `.breakRunning` with auto-start). **Executed:** M11c (`.command` + `.breakRunning` delivered
  **immediately**) and M11d (`.command` + `.awaitingNext`, immediately) → full-bundle green. AC-07
  ("does not trigger a second notification for the same focus"). **Fix now:** an integration test
  driving overtime → `finishOvertime()` / `convertToBreak()` through a coordinator with the notifier
  attached, with the control barrier, asserting no new request; or parameterise the unit test over the
  states the commands actually produce.

### Group C — Test strength and hygiene

- **[R8-F5] The new R7-F6 test hangs the gate forever on regression.** (T-F2.)
  `SessionPersistenceCoordinatorChainedIntentTests.wakeTitleWriteQueuesACommandWriteBehindItOnTheChain`
  awaits `SpySessionStoring.waitUntilTitleWriteBegins()`, an unbounded continuation, in a suite with no
  `.timeLimit`. **Executed:** under M13 it ran 753 s until killed; the host restarted and the last
  summary read `188 tests in 30 suites passed` — R7-F8(a)'s lost-summary shape. Unattended, `make test`
  never returns. `SessionPersistenceLifecycleRaceTests` already carries `.timeLimit(.minutes(1))` for
  this reason (F44). AC-14. **Fix now:** `.timeLimit(.minutes(1))` on the suite, and bound the
  handshake with `try #require(await eventually { … })`.

- **[R8-F7] The `SoundPlayer` barrier rests on a premise its fake breaks.** (S1-F6, S2-F7, T-F6.)
  `SoundPlayerTests.commandOriginNeverSounds` claims "the same premise" as
  `observeIgnoresCommandOrigin`, including "a fake that never suspends"; but `FakeSoundMuteStoring` is
  an `actor`, one instance per player, so `SoundPlayer.playIfNotMuted`'s hops return to the main actor
  in no guaranteed order. Delayed leaks survive (M11, M11b, S2n green), which both tests' comments
  concede. AC-11 `.command` carve-out. **Fix now:** one shared instance or a non-suspending
  `@MainActor` fake; restate the premise.

- **[R8-F8] R7-F8(a)'s class was fixed at the cited file only.** (S2-F5.) Indexing after a non-fatal
  `#expect` remains in `SessionPersistenceCoordinatorChainedIntentTests.chainedFocusPersistsInheritedIntentOntoItsOwnRecord`
  (`recorded[1]`), `…chainedFocusCompletedAtWakePersistsInheritedIntentOntoItsOwnRecord`, and
  `NotificationManagerStalenessTests.supersededGenerationDeliversInformationalOnly`
  (`fake.addedRequests[0]`); out of feature scope, `SettingsViewTests`' `toggleCheckboxes.first!`.
  **Fix now:** `try #require(...)` at all of them.

### Group D — Doc honesty (non-blocking; final batch)

- **[R8-F6] Artifacts asserting what the code disproves — the fourth consecutive round in which a fix
  paragraph introduced one.**
  - **(a)** (S1-F4, S2-F1) `NotePromptModel.attachNote`'s doc ("a titled focus start's
    `.taskNameRecord` write is one") and `docs/user-guide/notifications.md` ("Starting a focus with a
    task name is one such save, so if you did, that is the banner you will already see"). The write is
    attempted only when `SessionController.refresh` sets `manualIntentToRecord` on
    `isGenuineCompletion && completingFocusWasManualStart` — never at start. A titled focus ended early,
    or a chained focus (title via `performTitleWrite`), shows the history banner instead.
  - **(b)** (S1-F5, S2-F6) `chainedFocusCompletedAtWakePersistsInheritedIntentOntoItsOwnRecord`'s doc
    opens by describing `restore()`'s `inheritedIntentToRecordAcrossReconcile` branch in the present
    tense; `1595980` deleted it while editing the same doc's tail.
  - **(c)** (S2-F3) `AppComposition.completeLaunchWiring`'s doc: the old missing-`enrichmentStore` bug
    gave "a mute toggle that never saved". It saved (through `coordinator.saveSoundMuted` over the real
    store); it read back unmuted on every reopen, and the recent-task list was empty.
  - **(d)** (S2-F4, round 7's unfiled observation — **now confirmed by execution**)
    `FocusPickerModel.title`'s "Assigning inside `didSet` does not re-enter it": a standalone
    `@Observable` class with the same cap runs the observer twice (a plain class once). Production is
    correct because the second pass is a no-op; it explains round 7's B02 crash.
  - **(e)** (S1-F7, S2-F9) `sad.md` §11's "not what it passes" — leaving an argument out is a compile
    error, but the delegate's *values* are equally unobserved; say "not whether it passes each
    argument". Spec §8 R2-F17: "reachable by constructing a coordinator directly. No production code
    does; only `makePersistence` constructs one" contradicts itself, and `makePersistence`'s forward into
    `SessionPersistenceCoordinator.init`'s still-defaulted `enrichmentStore:`/`settingsStore:` is pinned
    by `SessionFlowIntegrationTests.enrichmentStoreSharesOnePhysicalContainer` (B1) and
    `launchProductionStoreWiringThreadsDurabilityAndSettingsStoreIntoTheCoordinator` (B2) — by test,
    not by compile error; `makePersistence`'s doc should name them. "~140 constructions" is 138.
  - Also, when R8-F1/F2 land: `sad.md` §11's `PopoverView` entry is removed, not amended.

  **Fix now**, as one batch **strictly after the last code batch**, per `CLAUDE.md`: re-read every
  comment in each touched symbol, grep for every file quoting each claim, state only what a named test
  or compile error backs.

### Deferred (carried forward in `spec.md` §8, owner Andrii R)

- **[R2-F16]** `NotePromptModel.refresh()`'s per-session actor round-trip — unchanged.
- **[R2-F17]** closed at round 7; its residual text is corrected under R8-F6(e).

## Verified clean / genuinely fixed (do not re-litigate in round 9)

- **48 mutations executed**: 26 RED, 9 compile errors, 13 GREEN (all accounted for above; B3a is
  equivalent — the second popover swap overwrites the first). RED coverage now includes AC-01 (B01),
  AC-01b (B6), AC-02 (B2), AC-03 (B7), AC-06 (D-AC06), AC-07 (B07, B07d, C-M11, B15), AC-07b (B16),
  AC-09 (B13, B14), AC-10 (B10), AC-11 (B1, C-S1), AC-12 (M18, C-M1), AC-13 (D-AC13, package-level
  `noteSurvivesReReconcile`), AC-14 (M12, M13, C-M12d), AC-15 (D-AC15).
- **Nine compile-error guards** on the composition path: M3, M3c, M3e, M8, M8b, M8c, NPM-c, NPM-b, NSSM.
- **R7-F6's `restore()` deletion is sound**; the new ordering test's handshake and poll are correct
  when the code is correct (the hang is only on regression — R8-F5).
- **Architecture boundaries hold**: `Packages/FocusCore/Sources` imports `Foundation` only;
  `import SwiftData` in the app only in `FocusBarApp.swift`; no store write outside
  `SessionPersistenceCoordinator`; the only production `SessionPersistenceCoordinator(` is in
  `makePersistence` and the only production `NotePromptModel(` in `makeLaunchRestoreTask`; no
  `.xcodeproj` in the diff; FocusCore public API untouched in this pass.
- **Privacy §6.1 clean**: no logging/network APIs; `UserDefaults` holds only the two note-prompt
  boundary keys; no test references `UserDefaults.standard`; defaults domain byte-identical across all
  48 mutations.
- **No new line-number citations** in `c73f320..c3d909c` outside `_review/`.
- R7-F7 items 1, 2, 4, 5, 6, 7, 8 — corrected and true.

## Resolution

All 8 findings resolved via `AskUserQuestion` (Andrii R, 2026-09-24), one grouped call of four
questions: **all 8 "Fix now"**, each with the recommended option — R8-F1/F2 by making the view-layer
inputs required on the production path, dropping the test helper's NoOp default, adding hosted tests
over a real enrichment store, and removing the self-deferral from `sad.md` §11; R8-F3 by moving title
supply into `FocusPickerModel`; R8-F4 with a Finish/Convert integration test asserting no new request;
R8-F5/F7/F8 in full; R8-F6 as the final batch. **None deferred, none dismissed.**

## Gate

**CHANGES REQUESTED** — all findings return to `implement`. Order (the doc batch must be last):

1. **R8-F5** — first, so a regression in any later batch cannot hang the gate.
2. **R8-F1, R8-F2** — the defaulted-input class at the view layer; five mutation-proven one-token reverts.
3. **R8-F3, R8-F4** — two AC paths with no failing test.
4. **R8-F7, R8-F8** — test strength and hygiene.
5. **R8-F6** — the artifact sweep, **after** everything above, with the quoting-file grep.

Re-review the changed surface afterward — **round 9**, filed as `review-<date>-round9.md`.

The positive signal, with its evidence: **the gate is stable for a fourth round** (6/6 app, 4/4
package clean runs); **the artifact chain is intact for an eighth**; every hop round 7 named is now a
compile error (9 mutants), and every test added by the round-7 pass fails under at least one mutant of
the path it claims to pin.

The pattern, stated precisely. **Round 7's fix enumerated the class within the file it was cited in.**
It walked every defaulted parameter on the composition functions in `FocusBarApp.swift`, but not the
SwiftUI initialisers those functions call, and it met the one it could not close quickly by deferring
it itself. **Round 8's addition to the rule**: the enumeration follows the *data path* (composition →
view initialiser → rendered section), not the file boundary; and a residual the fix cannot close goes
back to the user as a question — `sad.md` §11 records decisions, it does not make them.
