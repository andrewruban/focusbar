# Review — session-flow — round 7 — 2026-09-24

**Verdict: CHANGES REQUESTED**

| | |
|---|---|
| Scope | `git diff a5f56084..HEAD` on `sdd/session-flow` at `270d284` — round 7, re-reviewing the whole feature diff after the round-6 fix pass (`bd192d1..270d284`, six commits: batches 1–6) |
| Diff stat (whole feature) | 91 files, 9,817 insertions / 119 deletions (57 commits) |
| Reviewers | three clean-context `sdd:reviewer` passes (opus, run in parallel, whole-feature diff, independent of each other): (1) stage-1 §4 US + §5 AC end-to-end trace with per-finding verdicts on all 15 round-6 findings; (2) stage-2 quality/conventions/concurrency/security/doc-honesty, the six round-6 commits read individually; (3) test adequacy — **43 mutations executed in an isolated git worktree** (new this round: round 6 mutated the shared tree while two readers worked in it) |
| Baseline read | `spec.md` §4/§5/§6/§6.1/§7/§8, `sad.md` (+ `target_surfaces`), all Accepted `adr/`, `data-model.md`, `migrations/`, `contracts/`, `tasks.json`, `tasks/tracker.md`, `CONTEXT.md`, `CLAUDE.md` (incl. the doc-honesty rule added after round 6), `docs/features/timer-core/contracts/public-api.md`, the round-6 record, `docs/user-guide/notifications.md` |
| Gate | `make vet` → clean. **FocusCore 89 tests / 16 suites · FocusData 63 / 12 · app bundle 476 / 74** — all green (review owner's run: 41 s wall; +1 FocusData and +5 app tests since round 6, matching the round-6 additions) |
| Gate stability | **7 of 7 clean-tree full-bundle runs green** (review owner 1/1; test-adequacy reviewer 6/6, 18.7–19.4 s test time, the last run after all mutations as a restoration check). No red to attribute. R4-F9's flake class quiet for a third round. |
| NFR §6 | `recordTaskName` p50 0.509 ms / **p95 0.740 ms** · `attachNote` (200 chars) p50 0.245 ms / **p95 0.508 ms** · autocomplete full path **p95 0.348–0.418 ms** (in-memory filter alone p95 0.0034–0.0039 ms) — all vs ≤50 ms. Retained storage **806–839 B** vs ≤2 KB (journal-inclusive 2,858 B, excluded by §6's own definition note). Notification delivery still honestly **unmeasured** (0 `TestClock` in `NotificationManagerTests`). |
| Isolation proof | Worktree at `270d2841`: `git status --porcelain` empty, `git diff HEAD` 0 bytes after the last mutation. Main tree untouched (the review owner confirmed the worktree's `xcodebuild` wrote to its own DerivedData, keyed by its own `WorkspacePath`). `com.focusbar.app` defaults domain identical before and after (`notePromptBoundaryEstablished = 1`; no test UUID leaked). |

## Trace summary

**No user story and no acceptance criterion has dropped out of the chain — the seventh consecutive
intact round.** All 7 §4 user stories have ≥1 AC and ≥1 `sad.md` §6 flow; all 16 §5 ACs (AC-01…AC-15
incl. AC-07b) appear in `tasks.json`, reach production code, and all 16 tasks are `done` in
`tracker.md`. No AC is marked `added-by-fix`. Round 6's two AC coverage holes (R6-F6 AC-14, R6-F7
AC-12 Skip) are closed at the level they were filed.

**But the chain being intact is not the same as each link being pinned.** Mutation found two AC paths
that reach code and have a test *nearby* but none that fails when the path breaks: AC-01's title
through `PopoverView`'s `onStart` (R7-F3) and AC-07's Finish / Convert-to-Break tap dispatch (R7-F4).
Both were invisible to reading — the trace table shows a test for each AC — and only execution
exposed them.

## Round-6 per-finding verdicts

| # | Verdict | Evidence |
|---|---|---|
| R6-F1 | **CLOSED** | M1 (`.forward`→`.reverse` in `SessionStore.loadHistory`) RED in both `loadHistoryReturnsOldestFirst` and `realSessionStoreOffersTheOldestUnnotedFirst`. The app test's "on-disk" label overclaims — R7-F8 |
| R6-F2 | **CLOSED-WITH-NEW-DEFECT** | The delegate hop is a compile error (M2: `missing argument for parameter 'launchRestore' in call`). One hop down, `completeLaunchWiring` → `wirePersistence(notePrompt:)` is still defaulted and M3 is full-bundle green; four new docs claim the revert is impossible — R7-F1 |
| R6-F3 | **CLOSED** | M4, M5 both compile errors (`missing argument for parameter 'notePromptBoundaryStore'`) |
| R6-F4 | **CLOSED** | M6 RED at `consecutiveEnrichmentWriteFailures → 0 == 1`; M7 compile error |
| R6-F5 | **CLOSED** | M9 RED at `requestAuthorizationCallCount → 1 == 0`. Barrier premise (main-actor FIFO Task start) unstated — R7-F8 |
| R6-F6 | **PARTIALLY CLOSED** | Branch deletion RED (M13); `chainedThrowing` unwrap GREEN (M12) although the test's doc claims it goes red; `restore()`'s copy deletable full-bundle green (M14) — R7-F6 |
| R6-F7 | **CLOSED** | M15, M16 RED; `sad.md` §11's exit condition now fires (M17 `buttons.count → 2 == 1`). Crash-on-failure nit — R7-F8 |
| R6-F8 | **NOT CLOSED** | R5-F12's downgrade makes the regression produce `[informational, informational]` (M10), so the identity check reduces to a count; M11 (`.command` delivered 20 ms late) GREEN. Comment names an unreachable value. Sweep missed `commandOriginNeverSounds` (S2 GREEN) — R7-F5 |
| R6-F9 | **CLOSED** | Replacement text matches `attach(to:)` → `pendingWrite` → `drainPendingWrite()`'s `await tail.value` |
| R6-F10 | **CLOSED** (residual) | "Nothing is stored" matches `performEnrichmentWrite`'s pre-operation guard; the adjacent banner-identity sentence is timing-dependent — R7-F7 |
| R6-F11 | **PARTIALLY CLOSED** | Bullet amended, case count 8→9 verified; sweep missed `sad.md` §4, and "internal-to-the-app-target" is false — R7-F7 |
| R6-F12 | **CLOSED-WITH-NEW-DEFECT** | Flow 1 note accurate on *when*; "same copy" is false — `informationalRequest(like:)` keeps the original title/body — R7-F7 |
| R6-F13 | **CLOSED** | M19 RED at the `NoticeBannerView.text(for: .enrichmentWriteFailure)` assertion |
| R6-F14 | **CLOSED** | Row wording updated; "unmeasured" still correct |
| R6-F15 | **CLOSED** | `historyReads` gone; comment narrowed. Sibling type doc left unchanged — R7-F7 |

**10 closed, 2 partially closed, 2 closed-with-new-defect, 1 not closed.**

## Findings and resolutions

All 8 findings resolved with the user (Andrii R) via `AskUserQuestion`, 2026-09-24, in one grouped
call of four questions. **All 8 resolved "Fix now"; none deferred, none dismissed.** Citations are by
symbol per `CLAUDE.md`.

### Group A — Stage-1, the defaulted-parameter silent-revert class (blocking)

- **[R7-F1] R6-F2's structural fix moved the revert one hop down, and four docs say it is gone.**
  All three reviewers, independently. `AppComposition.wirePersistence` still declares
  `notePrompt existingNotePrompt: NotePromptModel? = nil`, `restoreTask existingRestoreTask: … = nil`
  and `coordinator existingCoordinator: … = nil`; `completeLaunchWiring` forwards
  `launchRestore.notePrompt` / `launchRestore.task` / `coordinator` into them. **Executed:** M3 (drop
  `notePrompt:`) → 476/74 green, restoring R5-F1's second model via `existingNotePrompt ??
  NotePromptModel(...)`; M20 (drop `restoreTask:`) → 476/74 green, building a second
  `Task { restore() }` whose `hasCompletedRestore` guard, set only in a `defer`, does not stop an
  overlapping run. The only `completeLaunchWiring` test
  (`CompositionSettingsWiringTests.completeLaunchWiringMenuTargetOpensTheSameWindowController`) uses
  `FakeNotePromptBoundaryStoring()` defaulting to `established: true`, so neither model writes and
  nothing counts. **False docs:** `LaunchRestore`'s ("a caller physically cannot end up with two
  models"), `makeLaunchRestoreTask`'s ("the type now makes that structural"),
  `NotePromptModel.establishBoundaryIfNeeded()`'s ("there is no argument to omit that would silently
  rebuild a second model"), `completeLaunchWiring`'s parameter doc; `sad.md` §11's "the rest of the
  delegate's tail is covered via `completeLaunchWiring`" overstates for the same reason.
  AC-08, AC-12. **Fix now:** make all three non-defaulted (or pass `LaunchRestore` whole); add a
  `completeLaunchWiring` test over `CountingNotePromptBoundaryStoring(established: false)` asserting
  `establishmentWrites == 1`; correct the docs **after** the code lands.

- **[R7-F2] The same class survives on `enrichmentStore` and `NotePromptModel.init` — and R2-F17's
  deferral rests on one of them.** `makePersistence`'s, `completeLaunchWiring`'s and
  `makeLaunchRestoreTask`'s `enrichmentStore: … = nil`; `NotePromptModel.init`'s `coordinator: … = nil`
  and `boundaryStore: … = UserDefaults.standard`. **Executed:** M8 (drop it from production
  `completeLaunchWiring`) → green, autocomplete empty and mute never saved; M8b (drop it from
  production `makeLaunchRestoreTask`) → green, `NoOpSessionEnrichmentStoring.noteResolutionStatus`
  returns `true` for every session so the note prompt never offers. `completeLaunchWiring`'s only test
  itself omits `enrichmentStore:`, so tests run a different shape from production — R6-F4's split
  again. Dropping `makePersistence`'s argument from `resolveLaunchStores` makes
  `performEnrichmentWrite`'s nil guard report every enrichment write `.saved` while writing nothing:
  **R2-F17's "unreachable in production" (spec §8) is one deleted argument from reachable**, with no
  test reading enrichment behaviour through `resolveLaunchStores`' coordinator. The next §8 item
  (R4-F14 → R4-F3) records an "unreachable" judgement that proved to be live behaviour. AC-03, AC-04,
  AC-11, AC-12. **Fix now:** remove every one of these defaults (spec §8 already names this as R2-F17's
  "default fix"); pass values explicitly at test call sites; update R2-F17's §8 entry to match.

### Group B — Stage-1, AC paths reachable by no failing test

- **[R7-F3] AC-01: the popover can drop the typed title with the gate green.** `PopoverView`'s
  `onStart: { duration, title in controller.start(focusDuration: duration, title: title) }` is the only
  UI route to `controller.start`. **Executed:** B01 (`title: nil`) → 476/74 green. The one test through
  this closure, `PopoverViewTests.storedDurationActionStartsMatchingFocus`, passes `nil` as the title.
  One broken wiring would silently lose the focus name, recent-task recording (AC-04) and chained
  intent inheritance (AC-14). **Fix now:** drive `focusPicker.onStart(duration, "write the report")`
  through the hosted popover and assert `controller.displayedIntent == "write the report"`.

- **[R7-F4] AC-07: the overtime notification actions' tap dispatch is pinned by nothing.**
  `NotificationManager.handleTappedAction`'s `finishOvertime` / `convertToBreak` cases. **Executed:**
  B07 (Convert to Break → `finishOvertime()`) and B07d (Finish → `convertToBreak()`) each full-bundle
  green. Only `startNextActionIdentifier` is ever passed to `handleTappedAction` in tests; the other two
  identifiers appear only in category-layout assertions. AC-07 ("tapping an action issues the same
  command the equivalent popover button would"). **Fix now:** one tap-dispatch test per action — drive
  the controller to `.overtime`, deliver, tap, assert the resulting controller state.

### Group C — Test strength

- **[R7-F5] R6-F8 is not closed, and its sweep missed the sibling.** `observeIgnoresCommandOrigin`:
  both `observe` calls take their generations before either Task runs, so a leaked `.command` overtime
  delivery is a superseded generation and R5-F12 downgrades it — M10 shows
  `["session-flow.informational", "session-flow.informational"]`. The identity assertion therefore
  equals `count == 1` sampled after `eventually { count >= 1 }`: **M11 (`.command` delivered 20 ms
  late) GREEN** — exactly the race R6-F8 was filed on. Its comment ("would leave
  `[overtime, informational]`… immune") names an unreachable value — R6-F5's failure recurring inside
  R6-F8's fix. `SoundPlayerTests.commandOriginNeverSounds` has the same shape (`completionSound` maps
  both events to `.focusEnd`): S1 RED, **S2 (delayed) GREEN**; commit `ab09cfe` said the sweep found no
  other instance. AC-07, AC-11 `.command` carve-out. **Fix now:** R6-F5's control-instance barrier for
  both — the SUT receives only the `.command` event and asserts `addedRequests.isEmpty` /
  `playCount == 0`; rewrite both comments.

- **[R7-F6] R6-F6's test does not pin what its doc says it pins.**
  `chainedFocusCompletedAtWakePersistsInheritedIntentOntoItsOwnRecord`'s doc: "reverting that wrap, or
  deleting the branch outright, must turn this red". **Executed:** M13 (delete) RED; **M12 (unwrap
  `chainedThrowing` in `performWakeRealignment` to a bare `await performTitleWrite`) GREEN** — round
  6's resolution explicitly required a `writeLog` ordering assertion that was not added, and commit
  `b7b71a1` mutation-verified only the deletion. `restore()`'s copy of the branch is deletable
  full-bundle green (M14); the commit itself calls it dead in production. AC-14. **Fix now:** add the
  ordering assertion (a transition write started while the wake write is in flight, order asserted on
  the spy's `writeLog`), or narrow the doc if it cannot be built; delete the dead `restore()` branch or
  record in `sad.md` §11 why it stays.

### Group D — Doc honesty and test hygiene (non-blocking)

- **[R7-F7] Artifacts asserting what the code disproves — four of them introduced or missed by
  round-6 fixes.**
  1. `sad.md` §6 Flow 1 "Corrected (review round 6, R6-F12)": "converge on the same
     `makeRequest`/`informationalRequest` copy" — false; `informationalRequest(like:)` keeps the
     actionable request's title/body ("Ready for a break.") and swaps only the category, while Flow J
     uses `makeRequest`'s `.focus`/`.breakRunning` copy. They share the **category**, not the copy.
  2. `sad.md` §4: "introduces no new public contract or library surface" — the claim R6-F11 corrected
     elsewhere; `FocusCore` gains `SessionStoring.updateSessionTitle(_:for:)` and a public
     `PendingNotice` case. `_audit/data-model-2026-09-17.md` quotes it. And `api-sync-report.md`'s new
     "internal-to-the-app-target extensions" is false — both live in `Packages/FocusCore`'s public API.
  3. `docs/user-guide/notifications.md` (the paragraph R6-F10 rewrote): "the popover shows a warning
     banner reading 'Your note, task name, or sound setting couldn't be saved.'" —
     `markStoreNotDurable()` queues only `.historyUnavailable`; `.enrichmentWriteFailure` is queued
     only inside `performEnrichmentWrite`'s durability guard, on a write attempt. **Adjudicated by the
     review owner** (stage-1 filed it, stage-2 read the paragraph as correct): stage-1 is right on the
     mechanism, but it is conditional — a focus started with a task name already raised the enrichment
     banner via its `.taskNameRecord` write. The sentence states as unconditional what holds only in
     that case. `NotePromptModel.attachNote`'s "already on screen" shares the timing assumption.
  4. `SpySessionStoring.updatedTitles` ("overrides the port's default no-op") and
     `SessionStoreUpdateTitleTests`' doc ("the port carries a default no-op extension") — present tense
     about a default removed at R4-F3.
  5. `CLAUDE.md`'s new writing rule: "round 6's fix for a non-existent banner-copy claim" — that fix
     was R5-F8, landed in round 5's pass (`3381cef`); round 6 *found* its side-effect (R6-F10).
  6. `SuspendingHistorySessionStoring`'s type doc still says "the exact interleaving
     `applicationDidFinishLaunching` produces" — R6-F15 corrected the using test's comment to "the
     mirror image of production" and left the type doc.
  7. `hostedSkipButtonThroughPopoverViewReachesTheModel`: "a pending note prompt is the only content on
     screen" (the idle `focusPicker` renders too), and its `.filter { $0.title.isEmpty }` filters
     nothing (`findAllButtons`' own doc: every SwiftUI button's `.title` is empty).
  8. `SessionPersistenceCoordinatorTests`' "mirrors .settingsWriteFailure's own copy assertion above" —
     it is below, in another suite; cite by symbol.

  **Fix now**, as one batch that lands **strictly after the last code batch** (R7-F1/F2/F6 rewrite
  docs these touch), with a grep for every other file quoting each corrected claim — per `CLAUDE.md`.

- **[R7-F8] Test hygiene.** (a) `PopoverViewTests`' `buttons[0]` and `noteButtons[0]` follow a
  non-fatal `#expect(… count == 1)`: **executed** M18 (delete Skip) → `(buttons.count → 0) == 1` then
  `Fatal error: Index out of range`, the host restarted, and the summary read `0 tests … passed` — the
  gate still goes red but every other result from that launch is lost. Use `try #require(buttons.first)`.
  (b) `realSessionStoreOffersTheOldestUnnotedFirst` is named "over a real on-disk SessionStore" but uses
  `makeTestContainer()` (`isStoredInMemoryOnly: true`, SchemaV2); the ordering still discriminates (M1),
  so it is a label — use `makeTestContainer(at:)` or rename. (c) The R6-F5 barrier's comment says it
  "proves the window was long enough" without stating its premise (main-actor Tasks start in creation
  order) — the premise `NotificationManager`'s own `observationGeneration` doc calls unreliable. State it.

### Observation (not filed)

- Mutation B02 (`prefix(max + 1)` in `FocusPickerModel.title`'s `didSet`) crashed the test host
  instead of failing an assertion, which would fit `didSet` re-entering under `@Observable` —
  contradicting its doc "Assigning inside `didSet` does not re-enter it". **Unconfirmed** (no stack
  trace), and the production cap is exercised green by `FocusTitleBoundTests` (B02c RED at
  `title.count → 201 == 200`). Worth a stack trace during the R7-F7 doc pass before that sentence is
  re-read under the rule; not filed without evidence.

### Deferred (carried forward in `spec.md` §8, owner Andrii R)

- **[R2-F16]** `NotePromptModel.refresh()`'s per-session actor round-trip — re-verified unchanged.
- **[R2-F17]** `performEnrichmentWrite`'s nil-store guard returning `.saved` — **its premise is
  challenged by R7-F2**; the R7-F2 fix makes it structurally unreachable, after which the entry should
  be closed or restated, not carried as-is.

## Verified clean / genuinely fixed (do not re-litigate in round 8)

- **43 mutations executed** in an isolated worktree — table in the test-adequacy report; the RED ones
  cover AC-02 (B02c), AC-03 (B03), AC-04 (A04, A04b), AC-05 (A05), AC-07b (B07b), AC-08 (B08, 7 tests),
  AC-09 (B09), AC-10 (B10), AC-11 (B11, B11b), AC-12 (B12, B12b, M15–M17), AC-14 (B14, B14b, M13),
  AC-15 (B15), and R6-F1/F3/F4/F5/F7/F13 as listed above.
- **Four compile-error guards now exist** (M2, M4, M5, M7) — R6-F3 and R6-F4 closed in the strongest form.
- **Architecture boundaries hold**: `Packages/FocusCore/Sources` imports `Foundation` only;
  `import SwiftData` in the app only in `FocusBarApp.swift`; every store mutation routes through
  `SessionPersistenceCoordinator`; no `.xcodeproj` in the diff; `TimerEngine`/`FocusSession` untouched.
- **No new concurrency hazard from round 6**; the live `performTitleWrite` is drained at exit as
  R6-F9's rewrite now states.
- **Privacy §6.1 clean**: no logging/network APIs; `UserDefaults` holds one `Bool` and one `UUID`; the
  defaults domain was byte-identical across all 43 mutations and 7 full runs.
- **No new line-number citations** in lines added across the feature diff.

## Resolution

All 8 findings resolved via `AskUserQuestion` (Andrii R, 2026-09-24), one grouped call of four
questions: **all 8 "Fix now"**, each with the recommended option — R7-F1/F2 by removing every default
in the cluster so each revert is a compile error, plus an unestablished-boundary `completeLaunchWiring`
test; R7-F3/F4 with a hosted title-through-popover test and one tap-dispatch test per overtime action;
R7-F5 with the control-instance barrier for both `.command` tests; R7-F6 with the `writeLog` ordering
assertion (or a narrowed doc) and the dead `restore()` branch deleted or justified; R7-F7/F8 in full, as
the final batch. **None deferred, none dismissed.**

## Gate

**CHANGES REQUESTED** — all findings return to `implement`. Order (the doc batch must be last):

1. **R7-F1, R7-F2** — the silent-revert class, one level below where round 6 closed it; four
   mutation-proven one-token reverts, each restoring a shipped-feature defect with the gate green.
2. **R7-F3, R7-F4** — two AC paths with no failing test.
3. **R7-F5, R7-F6** — R6-F8 not closed; R6-F6's doc overclaims.
4. **R7-F8** — test hygiene.
5. **R7-F7** — the artifact sweep, **after** everything above, with the quoting-file grep.

Re-review the changed surface afterward — **round 8**, filed as `review-<date>-round8.md`.

The positive signal, with its evidence: **the gate is stable for a third round** (7/7 clean runs, no
red); **the artifact chain is intact for a seventh**; round 6 closed 10 of 15 findings, four of them by
compile error; and this round's review process improved — mutation moved into an isolated worktree
with executed proof that the main tree and the defaults domain were untouched.

The pattern, stated precisely. **Round 6's fix stopped at the hop the finding cited.** R6-F2 named
the delegate → `completeLaunchWiring` hop; the fix made *that* hop structural and wrote four sentences
generalising the guarantee to the whole path, one call above three still-defaulted parameters. R6-F8
named a sampling race; the fix added an identity check whose discriminating value R5-F12 had already
made unreachable. **Round 7's addition to the rule**: when a finding names one instance of a class,
the fix enumerates the class — every defaulted parameter on the path, every `.command`-origin test,
every claim of "structural" — and each sentence that generalises must name the compile error or the
test that backs *each* hop, not the one that was cited.
