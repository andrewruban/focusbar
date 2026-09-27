# Review — session-flow — round 6 — 2026-09-20

**Verdict: CHANGES REQUESTED**

| | |
|---|---|
| Scope | `git diff e9f07ab7..HEAD` on `sdd/session-flow` — round 6, re-reviewing the whole feature diff after the round-5 fix pass (`f0028ab..6e2073d`, five commits: batches 1–5) |
| Diff stat (whole feature) | 89 files, 8,929 insertions / 117 deletions |
| Reviewers | three clean-context `sdd:reviewer` passes (opus, high effort, run in parallel, whole-feature diff, independent of each other): (1) stage-1 §4 US + §5 AC end-to-end trace with explicit per-finding verdicts on all 16 round-5 findings; (2) stage-2 quality/conventions/concurrency/security/boundary-violations, closest scrutiny on the five round-5 fix commits read individually; (3) test adequacy — **29 deletion/mutation tests actually executed**, tree restored and verified byte-identical afterward |
| Baseline read | `spec.md` §4/§5/§6/§6.1/§7/§8, `sad.md` §5/§6/§9/§10/§11 + `target_surfaces`, all three Accepted `adr/`, `data-model.md`, `migrations/`, `contracts/api-sync-report.md`, `tasks.json`, `tasks/tracker.md`, `CONTEXT.md`, `CLAUDE.md`, `docs/features/timer-core/contracts/public-api.md`, all five prior review records, `docs/user-guide/notifications.md`, `docs/troubleshooting/notifications.md` |
| Gate | `make vet` → clean (`Build complete!`). **FocusCore 89 tests / 16 suites · FocusData 62 tests / 12 suites · app bundle 471 tests / 74 suites** — all green. |
| Gate stability | **16 of 17 clean-tree full-bundle runs green** (review owner 1/1; test-adequacy reviewer 14/15), of which **3 under deliberate 16-way CPU contention** — `uptime` load average **64.50 on a 12-core host**, wall clock 19.75 s vs 19.1–20.4 s unloaded, no measurable degradation. The single red is reported **unattributed**: the reviewer's grep pattern dropped the `✘ Test "…"` lines and `tail -20` cut them off, so the failing test name was lost. It did not recur in 14 subsequent runs. Recorded honestly rather than assigned to a suite. R4-F9's flake class stays open-but-quiet for a second round. |
| NFR §6 | Re-measured on-disk: `recordTaskName` p50 1.414 ms / **p95 2.127 ms** · autocomplete keystroke→list full path p50 0.237 ms / **p95 0.353 ms** (in-memory filter alone p95 0.0034 ms) · `attachNote` (200 chars) p50 0.830 ms / **p95 1.180 ms** — all vs ≤50 ms. Storage **802–811 B retained** vs ≤2 KB. The notification-delivery row remains honestly marked `unmeasured`, independently re-verified twice: `TestClock` appears in `NotificationManagerStalenessTests` only to drive the engine, and `NotificationManagerTests` contains no clock at all. |

## Trace summary

**No user story and no acceptance criterion has dropped out of the chain — the sixth consecutive
intact round.** All seven §4 user stories have ≥1 AC and ≥1 `sad.md` §6 flow (US-04 via §6's own
coverage table as a parallel step inside Flow 1; AC-06 via the explicit non-runtime N/A); all 16 §5
ACs (AC-01…AC-15 incl. AC-07b) appear in `tasks.json` `acs`, reach production code, and all 16 tasks
are `done` in `tracker.md`. `data-model.md`'s three `@Model` types match `SchemaV3.swift` exactly
(`StoredSessionNote`, `StoredRecentTask`, `StoredNotificationSoundPreference`; additive-only,
`.lightweight`). No AC is marked `added-by-fix`. The UI-surface trace (`target_surfaces:
[desktop-app]`) holds without qualification for a second round — R5-F4's deletion of
`typedTextSurvivesAFailedSave` did not open a hosted-surface hole.

**Two AC-level coverage holes survive the round-5 pass**, both filed below: AC-14's *reconcile* half
(R6-F6) and AC-12's Skip/`PopoverView`-closure half (R6-F7). Both reach production code; neither
reaches a test.

**The round-5 fix pass is real, and 11 of 16 findings are closed with executed evidence.** Nine
round-5 fixes were mutation-proven RED this round, including all three halves of R5-F1's ordering
guarantee, R5-F3's now-runtime-derived 16.0 pt threshold (which correctly rejects the exact 15.0 pt
three-`Divider()` substitution that defeated round 4), R5-F12's informational downgrade, and R5-F9's
per-row identity. R5-F14 is closed by a **compile error**, the strongest available proof:
`App/FocusBar/FocusBarApp.swift:882:41: error: missing argument for parameter
'notePromptBoundaryStore' in call`. Seven of the eight fail-silent tests R5-F10 named are genuinely
discriminating now, and `SettingsWindowControllerTests`' 15 fixed 50 ms waits — round 5's named
suspects — were mutation-proven **not** vacuous, vindicating round 5's "the remaining fail-loud
sleeps stay".

**The recurrence pattern did not break, and this round it recurred *through its own fix* twice.**
R5-F8 was filed because a doc described banner copy that did not exist. Its fix corrected that
quotation — and introduced a *new* false sentence into the same paragraph (R6-F10). R5-F1 was filed
because a fix's comment asserted a guarantee the call graph did not provide. Its fix asserts a
structural guarantee the *signature* does not provide (R6-F2). And round 5's explicit carried
instruction — "*when batches land in sequence, re-run the artifact sweep after the last code batch,
not before it*" — was not executed: batch 4 (docs, `f501235`) again landed before batch 5 (code,
`6e2073d`), and no artifact batch followed it. R6-F12 is the direct consequence.

**Reviewer disagreements, resolved on the code by the review owner** (round 5's process note:
settled by reading, not by majority).

1. **R6-F9 — stage-2 vs test adequacy.** Test adequacy reported `performTitleWrite`'s docs "honest";
   stage-2 found the closing sentence false. **Stage-2 is correct, and both are partly right**: the
   "WHAT CHAINING THE RECONCILE SITES BUYS" paragraph *is* honest (it withdraws the durability claim
   R5-F5 was filed on), but the sentence after it is not. Verified from source: the live
   `performTitleWrite` call executes inside the closure assigned to `self.pendingWrite` in
   `attach(to:)`, and `drainPendingWrite()` does `await tail.value` on that very task — which cannot
   return until the whole closure, title write included, completes. Test adequacy's judgement was
   scoped to the paragraph above; it did not reach the sentence.
2. **R6-F4 — stage-2's framing corrected.** Stage-2 filed `coordinatorForNotePrompt` as a live
   `CLAUDE.md` boundary violation ("every note write bypasses the coordinator"). It is not one:
   `AppDelegate.applicationDidFinishLaunching` passes `coordinatorForNotePrompt: coordinator`
   explicitly. The defect is real but narrower — an optional, defaulted parameter whose production
   shape no test executes — and it is filed at that severity, not as a boundary breach.
3. **R5-F1's status — test adequacy vs stages 1+2.** Test adequacy proved R5-F1 CLOSED by three
   mutations at the `wirePersistence` level. Stages 1 and 2 independently found the *delegate →
   `completeLaunchWiring`* forwarding unpinned and silently revertible. Not contradictory: the
   mutations tested a level below the hop that is broken. Both results stand; R6-F2 carries the
   residual.

## Round-5 per-finding verdicts

| # | Verdict | Evidence |
|---|---|---|
| R5-F1 | **PARTIALLY CLOSED** | `LaunchRestoreBoundaryOrderingTests.concurrentLaunchEstablishmentsEstablishTheBoundaryOnce` goes RED at `(establishmentWrites → 2) == 1`, reproducing round 5's measured defect; deleting the establish call and reordering it after `restore()` both go RED. Residual: the production forwarding hop — R6-F2 |
| R5-F2 | **CLOSED** | `SessionStoreUpdateTitleTests` passes against the real `SessionStore.updateSessionTitle(_:for:)` (sync `throws` in an `actor`, now the live witness); the "must match `async throws`" claim is gone from both the port doc and `spec.md` §8 |
| R5-F3 | **CLOSED** | Threshold is now runtime-derived (16.0). Executed: three `Divider()`s → `Expectation failed: (deniedHeight - baseline → 15.0) >= (oneLineOfGuidance + 3 → 16.0)`. All three numbers in its doc (13.0 / 17.0 / 15.0) reproduce; the 2 pt window is recorded in `sad.md` §11 with a delete-don't-retune exit rule |
| R5-F4 | **CLOSED as resolved** | Tautology deleted with an in-place comment; debt in `sad.md` §11. Replacement `hostedNoteFieldIsGenuinelyBound` is genuine (severing the binding → RED at `count → 250`). Debt text re-verified accurate: deleting `Button("Save")` → 471/74 green. Understated on the Skip half — R6-F7 |
| R5-F5 | **PARTIALLY CLOSED** | Docs corrected correctly, including the honest retraction of the finding's own ⌘Q claim. The production change is pinned by nothing: unwrapping both `chainedThrowing` calls → 471/74 green. `66a414a` changed production only, no test file — R6-F6 |
| R5-F6 | **CLOSED** | `sad.md` §5 Correction and `adr/0002`'s Amendment both record the default's deletion; `public extension SessionStoring` carries no default |
| R5-F7 | **CLOSED** | `grep "modifies zero"` returns only `sad.md`'s retraction and `displayedIntent`'s citation *of* that retraction |
| R5-F8 | **CLOSED, with a new defect introduced by the fix** | `NoticeBannerView.message(for:)`'s copy now matches both quotations verbatim. But the same edit added a false sentence two lines below — R6-F10. Copy still pinned by no test — R6-F13 |
| R5-F9 | **CLOSED** | Poll is on the assertion's own condition (`eventually { model.recentTaskNames == remaining }`); per-row identity RED at both `index → 1` and `index → 2` |
| R5-F10 | **PARTIALLY CLOSED** | 7 of 8 genuinely fixed and mutation-proven RED; `eventually` went from 2 → **11** call sites (140 `Task.sleep` remain repo-wide). `SettingsWindowControllerTests`' 50 ms waits proven not vacuous (5 tests RED). One regressed to unfailable — R6-F5; one sampling race — R6-F8 |
| R5-F11 | **CLOSED** | `perRecordStorageGrowth`'s assertion message names "RETAINED .sqlite growth"; `spec.md` §6's definition note is accurate. Journal figure measured 1,989–2,248 B across runs — run-variable exactly as that note predicts |
| R5-F12 | **CLOSED** | `supersededGenerationDeliversInformationalOnly` RED on removal (`categoryIdentifier → "session-flow.overtime"`), with a sanity assertion that the current generation still gets its buttons. Recorded in no artifact — R6-F12 |
| R5-F13 | **CLOSED** | Overclaiming sentence removed from `makeLaunchRestoreTask`; residual recorded in `sad.md` §11 |
| R5-F14 | **CLOSED** | Reversion is a **compile error** at `FocusBarApp.swift:882:41`. Applied at 1 of 3 sites — R6-F3 |
| R5-F15 | **CLOSED** | `failingEnrichmentWriteKinds`' example is now `.taskNameRecord`, verified against `attach(to:)`'s closure and R4-F2's `.note` retry path |
| R5-F16 | **CLOSED** | `pendingWrite`'s `SCOPE OF THIS LIST` paragraph; grep-verified that the four `performEnrichmentWrite` producers and `commitSettings`' `saveSettings` are the complete off-chain set |

## Findings and resolutions

All 15 findings resolved with the user (Andrii R) via `AskUserQuestion`, 2026-09-20, in two grouped
calls of four questions each. **All 15 resolved "Fix now"; none deferred, none dismissed.** Citations
are by symbol per `CLAUDE.md`; verify current line numbers when re-entering `implement`.

### Group A — Stage-1, production behaviour at risk

- **[R6-F1] `loadHistory()`'s oldest-first ordering — the contract three AC-12/AC-08 behaviours rest
  on — is asserted by no test; reversing it ships green through the entire gate.**
  `Packages/FocusData/Sources/FocusData/SessionStore.swift` (`loadHistory()`'s
  `descriptor.sortBy = [SortDescriptor(\.completedAt, order: .forward)]`); consumers
  `App/FocusBar/Popover/NotePromptModel.swift` (`refresh()`, `establishBoundaryIfNeeded()`,
  `boundedEligibleSessions(from:)`). AC-12 ("exactly one pending prompt… **for the oldest unnoted
  focus first**"), AC-08. **Executed**: flipping `.forward` → `.reverse` → FocusCore 89/16 ✔,
  FocusData 62/12 ✔, app bundle 471/74 ✔, `** TEST SUCCEEDED **`, exit 0 on all three. The
  production consequence is not cosmetic: `establishBoundaryIfNeeded()` takes `sessions.last?.id` as
  the cutoff, so under a reversed order the boundary names the *oldest* session and
  `boundedEligibleSessions` returns `Array(sessions[(boundaryIndex + 1)...])` — an empty tail —
  meaning **the note prompt would never offer anything again**; `refresh()`'s "first eligible entry"
  also inverts AC-12's rule. The only oldest-first assertion in the repo,
  `App/FocusBarTests/NotePromptModelTests.swift` (`offersExactlyTheOldestUnnoted`), stubs
  `SpySessionStoring` with a hand-ordered array and its own comment states the assumption it is meant
  to prove (`// loadHistory returns oldest-first (FocusData, T10).`). **That is R4-F3's exact shape**
  — every test of the path runs a double that encodes the contract while the shipping adapter is
  never asked to honour it. Verified from source by the review owner: the only other occurrence of
  "oldest-first" under `Packages/FocusData/Tests` is an assertion *message* about phantom rows, not
  an ordering assertion. → **Fix now (both halves, per resolution)**: a `FocusData` adapter test
  recording ≥2 sessions with distinct `completedAt` asserting `loadHistory().sessions.map(\.id)`
  comes back oldest-first, **and** one app-bundle test driving `NotePromptModel.refresh()` over a
  real on-disk `SessionStore` rather than the stub.

### Group B — Stage-1/2, the defaulted-parameter silent-revert class

- **[R6-F2] R5-F1's fix is not structural: it is revertible by dropping one defaulted argument with
  the whole gate green, and four doc sentences assert a contract the signature contradicts.**
  `App/FocusBar/FocusBarApp.swift` — `AppComposition.completeLaunchWiring`'s
  `notePrompt existingNotePrompt: NotePromptModel? = nil` and its parameter doc ("*Taken as part of
  `LaunchRestore` rather than loose, so it cannot be omitted or mismatched*");
  `AppComposition.LaunchRestore`'s doc ("*`completeLaunchWiring` takes this whole value, not a loose
  task*"); `AppComposition.makeLaunchRestoreTask`'s doc ("*The boundary is established through the
  `NotePromptModel` the caller supplies*" … "*Passing `nil` builds a private model*"); and
  `App/FocusBar/Popover/NotePromptModel.swift` (`establishBoundaryIfNeeded()`'s doc:
  "*`AppDelegate.applicationDidFinishLaunching` builds it and threads that instance into both
  `makeLaunchRestoreTask` and `completeLaunchWiring`*"). AC-08, AC-12; `CLAUDE.md` comment-honesty.
  Found independently by the stage-1 and stage-2 reviewers; **verified from source by the review
  owner**. `completeLaunchWiring` takes `restoreTask: Task<Void, Never>` and a *defaulted*
  `notePrompt:` as two loose parameters, never `LaunchRestore`; the delegate destructures
  `launchRestore.task` and passes the two separately. `makeLaunchRestoreTask` has **no** `notePrompt`
  parameter — there is nothing to "supply" and no `nil` to pass; it unconditionally constructs
  `boundaryModel` and returns it. And the delegate builds no model at all. So deleting
  `notePrompt: launchRestore.notePrompt` from the one production call site **compiles**,
  `wirePersistence` falls to `existingNotePrompt ?? NotePromptModel(...)`, and R5-F1's two-model
  defect returns verbatim — caught by nothing, since the only `completeLaunchWiring` test omits
  `notePrompt:` and therefore already exercises the two-model branch, while the concurrent-pair test
  calls `wirePersistence` directly. **The sibling parameter immediately above it is non-defaulted and
  its doc spends four lines explaining that this is precisely what makes a revert a compile error** —
  the same commit (`e131514`) applied R5-F14's lesson to one parameter and not the one below it.
  → **Fix now, structurally (per resolution)**: `completeLaunchWiring` takes
  `launchRestore: AppComposition.LaunchRestore` and derives both values from it — what its doc
  already claims — and all four sentences are corrected to the real invariant: `makeLaunchRestoreTask`
  is the **sole constructor** of production's note-prompt model; every other path takes the returned
  `LaunchRestore.notePrompt`.

- **[R6-F3] R5-F14 was applied at one of three sites; omitting the boundary store at the other two
  still compiles and still writes into the shipped app's preference domain.**
  `App/FocusBar/FocusBarApp.swift` (`AppComposition.makeLaunchRestoreTask`'s
  `notePromptBoundaryStore: any NotePromptBoundaryStoring = UserDefaults.standard`, and
  `AppComposition.wirePersistence`'s identically-defaulted parameter). AC-08/AC-12; R4-F10
  hermeticity; spec §6.1. **Executed, and R5-F14 itself confirmed CLOSED**: dropping the argument at
  production's `completeLaunchWiring` call site is a compile error —
  `App/FocusBar/FocusBarApp.swift:882:41: error: missing argument for parameter
  'notePromptBoundaryStore' in call`. But dropping it from
  `CompositionPersistenceTests.boundaryIsEstablishedBeforeRestoreRuns`'s `makeLaunchRestoreTask(...)`
  call **compiles**, and after `defaults delete com.focusbar.app` and running only that suite, the
  shipped app's domain came back holding `"session-flow.notePromptBoundaryEstablished" = 1` **and**
  `"session-flow.notePromptBoundarySessionID" = "43A122B2-7B31-4ADA-8D28-1981D5CD10AF"` — a synthetic
  test session's UUID in the real app's preferences, the exact R4-F10 leak. (Domain restored to its
  found state by the reviewer.) R5-F14's own stated rationale — "production has exactly one call
  site, so requiring it costs nothing and makes the leak a compile error" — applies verbatim here.
  → **Fix now**: make it non-defaulted on `makeLaunchRestoreTask` and `wirePersistence` too.

- **[R6-F4] `makeLaunchRestoreTask`'s second, optional coordinator parameter means production's shape
  is executed by no test.** `App/FocusBar/FocusBarApp.swift`
  (`AppComposition.makeLaunchRestoreTask`'s `coordinatorForNotePrompt: SessionPersistenceCoordinator?
  = nil`, forwarded as `NotePromptModel(coordinator:)`, sitting alongside that same function's
  **non-optional** `coordinator:` parameter). `CLAUDE.md` — "all store access goes through
  `SessionPersistenceCoordinator`… a write that bypasses it is a failure nothing counts"; AC-10,
  AC-12. **Framing corrected by the review owner**: stage-2 filed this as a live boundary violation.
  It is not one — `applicationDidFinishLaunching` passes `coordinatorForNotePrompt: coordinator`
  explicitly, so production's note writes do route through the coordinator today. The real defect is
  the same silent-revert class as R6-F2/R6-F3: both test call sites omit the argument, so **every
  test runs a nil-coordinator model while production's shape runs in none** — the "the spy ran real
  code while the shipping adapter ran none" split that hid R4-F3 for four rounds, one level up. Were
  it ever dropped, nothing would increment `consecutiveEnrichmentWriteFailures`, no
  `.enrichmentWriteFailure` banner would appear, and `.storeNotDurable` would become
  indistinguishable from `.saved`. → **Fix now**: delete `coordinatorForNotePrompt` and build the
  model from the existing non-optional `coordinator:` — no call site legitimately wants two different
  coordinators — and pin it with a test that submits a note through
  `makeLaunchRestoreTask(...).notePrompt` against a throwing enrichment store and asserts the
  coordinator's `.enrichmentWriteFailure` notice fires.

### Group C — Stage-1, AC coverage holes

- **[R6-F6] AC-14's reconcile half reaches production code but no test — including the two call sites
  R5-F5 just rewrote.** `App/FocusBar/Session/SessionPersistenceCoordinator.swift` (`restore()`'s and
  `performWakeRealignment()`'s `if let name = inheritedIntentToRecordAcrossReconcile { try? await
  chainedThrowing { await self.performTitleWrite(name, for: emitted.id) } }` branches). AC-14 ×
  AC-08; `sad.md` §6 Flow F / Flow C. **Executed**: unwrapping both back to bare `await
  self.performTitleWrite(...)` → app bundle 471/74 ✔, `** TEST SUCCEEDED **`, exit 0.
  `SpySessionStoring.updatedTitles` is asserted in exactly two places, both driving the **live**
  `attach(to:)` closure; no test enters `restore()` or `performWakeRealignment()` with a non-nil
  `controller.inheritedIntentToRecord`, so deleting both blocks entirely also leaves the gate green.
  `66a414a` changed production only (`1 file changed, 72 insertions, 30 deletions`, no test file) and
  offered a *negative* check — "the two chained-intent regression tests stay green" — rather than the
  RED-on-reversion assertion round 4 made mandatory. This is R4-F3's shape one path over: the live
  half is executed and asserted, the reconcile half is neither. → **Fix now**: a coordinator test
  that seeds an inherited intent, drives `restore()` (or `performWakeRealignment()`) over a store
  emitting a chained session, asserts `updatedTitles` contains `(name, emitted.id)`, **and** asserts
  the chain link via `writeLog` ordering so unwrapping `chainedThrowing` is visible too.

- **[R6-F7] `sad.md` §11's Save-button debt understates the gap and implies the Skip half is covered
  when it is not.** `docs/features/session-flow/sad.md` §11 ("*The note prompt's Save button is wired
  by no test* … *only the `.borderless` Skip does [bridge to a discoverable `NSButton`]*") against
  `App/FocusBar/Popover/NotePromptView.swift` (`body`'s `Button("Skip", action: onSkip)`) and
  `App/FocusBar/Popover/PopoverView.swift` (`body`'s `NotePromptView(session:onSubmit:onSkip:)`
  closures). AC-12 ("type up to 200 characters **or skip it in one action**; skipping is permanent").
  `grep findAllButtons App/FocusBarTests/PopoverViewTests.swift` returns only the comment inside the
  deleted-test note: no test clicks Skip, and no test constructs `PopoverView` with a pending prompt
  and exercises either closure — so deleting Skip, or **swapping `onSubmit`/`onSkip` at the
  `PopoverView` call site**, leaves the gate green. The debt's own exit condition
  ("`findAllButtons(in:)` returns 2 instead of 1") is asserted nowhere, so **it can never fire** — a
  debt entry written in a shape that cannot alert anyone. → **Fix now**: add the hosted Skip click
  the debt text itself says is achievable today (which also pins `findAllButtons == 1`, arming the
  exit condition), and widen the §11 entry to name both actions and the `PopoverView` closures.

### Group D — Test strength

- **[R6-F5] R5-F10's own barrier made `observeDoesNotRequestPermissionOnChainedFocusStart`
  unfailable — strictly weaker than the test it replaced.**
  `App/FocusBarTests/NotificationManagerTests.swift`
  (`observeDoesNotRequestPermissionOnChainedFocusStart`) against
  `App/FocusBar/Notifications/NotificationManager.swift` (`observe`'s `if case .focus = state, origin
  == .command` guard; `requestPermissionIfNeeded()`'s `hasRequestedPermission` one-shot). AC-10; spec
  §6.1's "permission prompt appearing mid-focus" abuse case. Found independently by the stage-1 and
  test-adequacy reviewers. **Executed**: dropping `origin == .command` so a chained `.timer`-origin
  focus arrival also requests permission → `-only-testing:FocusBarTests/NotificationManagerTests` →
  `✔ Test run with 16 tests in 1 suite passed`, **EXIT=0**. `requestPermissionIfNeeded` sets
  `hasRequestedPermission` *before* its `await`, so the second call returns early and the count stays
  1: `eventually { fake.requestAuthorizationCallCount == 1 }` can never observe the 2 its own failure
  message names ("2 means the chained arrival also requested"). `git show f72915f` confirms the shape
  it replaced — `#expect(requestAuthorizationCallCount == 0)` after the `.timer` observe alone —
  **would** have gone red. The barrier fix traded a real (if racy) assertion for a vacuous one; this
  is the only one of R5-F10's eight sites that regressed. → **Fix now**, shape already proven both
  ways by execution: use a *separate* control `NotificationManager` + `FakeUserNotificationCentering`
  as the barrier (the pattern `SoundPlayerTests.mutedSilencesSound` adopted for exactly this reason)
  and restore `#expect(fake.requestAuthorizationCallCount == 0, …)` on the sut. Measured: **GREEN**
  against unmutated production, **RED** against the mutant
  (`Expectation failed: (fake.requestAuthorizationCallCount → 1) == 0`).

- **[R6-F8] `observeIgnoresCommandOrigin`'s polled barrier can be satisfied by the value it is meant
  to reject.** `App/FocusBarTests/NotificationManagerTests.swift` (`observeIgnoresCommandOrigin`)
  against `App/FocusBar/Notifications/NotificationManager.swift` (`observe`'s `guard origin == .timer
  else { return }`). AC-07's `.command` carve-out. `await eventually { fake.addedRequests.count == 1
  }` (`Support/EventuallyWait.swift`, 5 ms poll) returns the instant the count reaches 1; under the
  regression the count passes *through* 1 on its way to 2, so the test can pass on the defect it
  names. **Recorded honestly**: the test-adequacy reviewer's mutation of this site did go RED, so
  this is a sampling race, not vacuity — but the comment's claim that the shape "proves the window
  was long enough AND that the ignored event produced nothing" holds only for the first half.
  Contrast `SoundPlayerTests.commandOriginNeverSounds`, which asserts identity and is deterministic.
  → **Fix now**: assert identity, not count —
  `#expect(fake.addedRequests.map(\.content.categoryIdentifier) == ["session-flow.informational"])`.
  Per resolution, also re-audit all 11 `eventually` call sites for the same "poll on a value the
  regression passes through" shape before closing.

### Group E — Doc, comment and artifact honesty

- **[R6-F9] `performTitleWrite`'s doc states a ⌘Q residual the code disproves, contradicting
  `pendingWrite`'s own bullet 3 in the same file — the fourth round running this property's doc is
  wrong.** `App/FocusBar/Session/SessionPersistenceCoordinator.swift` (`performTitleWrite`'s doc,
  final paragraph: "*The one residual is a ⌘Q landing between the live record write and this
  follow-up, which `flushBeforeExit` will not await*"). `CLAUDE.md` comment-honesty; AC-14; the
  `pendingWrite` doc's own "*Verify by grep, not by trusting this text*". **Verified from source by
  the review owner, settling a reviewer disagreement**: the live call executes inside the closure
  assigned to `self.pendingWrite` in `attach(to:)` — `pendingWrite`'s bullet 3 says exactly this
  ("*the live call executes INSIDE the task this property holds*") — and `flushBeforeExit()` →
  `drainPendingOperations()` → `drainPendingWrite()` does `await tail.value` on that very task, which
  cannot return until the whole closure (`performTransitionWrite`, the observer fan-out,
  `performEnrichmentWrite(.taskNameRecord)` **and** `performTitleWrite`) has completed. The write
  *is* awaited at exit. R5-F5 already overturned one over-generalisation in this doc; this is a fresh
  one introduced by its fix. → **Fix now**: delete the sentence, or restate precisely — the live
  title write *is* drained at exit by virtue of living inside the chained task; what it is not is a
  separate chain **link**.

- **[R6-F10] R5-F8's fix introduced a new false user-facing claim into the same paragraph it
  corrected.** `docs/user-guide/notifications.md` ("The post-session note" section: "*the note is
  only held for as long as the app stays open, and it won't be there next launch*", added by
  `6e2073d`) against `App/FocusBar/Session/SessionPersistenceCoordinator.swift`
  (`performEnrichmentWrite`'s `guard isStoreDurable else { … return .storeNotDurable }`) and
  `App/FocusBar/Popover/NotePromptModel.swift` (`attachNote`'s `.storeNotDurable` branch). AC-12;
  spec §7's zero-tolerance note-loss KPI; `CLAUDE.md` comment-honesty. **Verified from source by the
  review owner**: the durability gate returns **before** running the operation (moved there by
  R4-F12), so on a degraded store the note text is never written anywhere — not to disk, not to the
  in-memory fallback container; `attachNote`'s branch records only `locallyResolved.insert(sessionID)`
  and the text is dropped. Nothing "holds" the note for the launch, and **the paragraph's own next
  line contradicts it** ("*treat anything you typed as unsaved*"). This is R5-F8's exact failure mode
  — a doc describing behaviour the code does not have — reintroduced *by R5-F8's fix*, in the last
  code batch, with no artifact sweep after it. → **Fix now**: "the note is discarded immediately —
  nothing is stored, even for this launch; the prompt simply closes so it isn't stuck on screen."

- **[R6-F11] The feature's contract artifact still asserts "No new public signature" after two
  additions to `FocusCore`'s public API.** `docs/features/session-flow/contracts/api-sync-report.md`
  (the bullet "*No new public signature — spec §3 Non-goal: `TimerEngine`'s frozen public API is
  untouched*"). `sad.md` §5's Correction (declared canonical); ADR-0002's Amendment; R5-F6's class.
  **Verified from source by the review owner**: this feature adds `SessionStoring.updateSessionTitle(_:for:)`
  — a new requirement on a `public protocol` in `Packages/FocusCore` — **and** a new `PendingNotice`
  case (`git show e9f07ab7` → 8 cases; HEAD → 9, `enrichmentWriteFailure`). The bullet conflates the
  true claim (`TimerEngine`'s API is untouched — spec §3 holds literally) with a false one about the
  whole public surface. `git log -- …/api-sync-report.md` returns exactly one commit, `f7b3b14`,
  predating both additions: round 3's `971d201` corrected `sad.md` §5, ADR-0002 and `tasks.json` for
  precisely this false claim and stopped short of the one artifact that is *about* the public
  surface; R5-F6 then corrected two of those three again without a grep sweep catching this fourth
  site. → **Fix now**: amend the bullet to record the narrow `SessionStoring` extension and the new
  `PendingNotice` case, pointing at `sad.md` §5's Correction as canonical. **The "no external
  interface / skip" decision itself is unaffected and stands.** Per resolution, run a grep sweep for
  every other file quoting each corrected claim before closing.

- **[R6-F12] Batch 5 changed AC-07-visible notification behaviour and no design artifact records it —
  the artifact sweep was again run before the last code batch.**
  `App/FocusBar/Notifications/NotificationManager.swift`
  (`handleLiveCompletion(resultingState:generation:)`'s `if isActionable, !isCurrentGeneration {
  request = Self.informationalRequest(like: request) }`) against `docs/features/session-flow/sad.md`
  §6 Flow 1 ("*request delivery (actions matching the resulting state)*") and Flow J (informational
  **only** for the auto-start-chained case) + the §6 coverage table, and
  `docs/user-guide/notifications.md` ("*If auto-start has already begun the next segment … it's
  informational only*"). AC-07 / AC-07b / AC-09. There is now a **second** informational path — a
  superseded observation generation — that none of those artifacts mentions, and AC-07's literal text
  ("carrying the action(s) matching the resulting state") no longer holds on it. Batch 4 (`f501235`,
  the artifact batch) landed **before** batch 5 (`6e2073d`, the code batch), and batch 5 touched only
  the user guide's note-prompt section, not the sentence enumerating when a notification is
  informational. **This is R5-F6's sequencing failure recurring, which round 5's Gate section
  explicitly instructed this round to prevent.** Found independently by the stage-1 and stage-2
  reviewers. → **Fix now**: add the superseded-generation branch to `sad.md` §6 (an `alt` on Flow 1
  or a note on Flow J) and one clause to the user guide. **Per resolution, also make "the artifact
  sweep runs after the last code batch" an explicit, ordered step in the round-6 fix plan.**

- **[R6-F13] R5-F8 replaced a false quotation with an unenforced true one.**
  `App/FocusBar/Popover/NoticeBannerView.swift` (`message(for:)`'s `.enrichmentWriteFailure` case)
  against `docs/user-guide/notifications.md` and `App/FocusBar/Popover/NotePromptModel.swift`
  (`attachNote`'s doc), both of which now quote the string **verbatim** and rest R4-F2's
  in-memory-resolution justification on it. AC-10, AC-12. The sibling copy *is* pinned —
  `SessionPersistenceCoordinatorTests` asserts `NoticeBannerView.text(for:) == "Your rhythm couldn't
  be saved."` for `.settingsWriteFailure` — but there is no equivalent for `.enrichmentWriteFailure`,
  so rewording it leaves both quotations stale with the gate green. → **Fix now**: add
  `#expect(NoticeBannerView.text(for: .enrichmentWriteFailure) == "Your note, task name, or sound
  setting couldn't be saved.")` beside the existing `.settingsWriteFailure` assertion.

- **[R6-F14] §6's notification-delivery row's justification went stale when batch 3 converted two of
  the waits it describes.** `docs/features/session-flow/spec.md` §6, row "Live-completion
  notification delivery" ("*every delivery test asserts only that a request was added to the
  notification center after an untimed `Task.sleep`*") against
  `App/FocusBarTests/NotificationManagerTests.swift` (`observeIgnoresCommandOrigin`) and
  `App/FocusBarTests/NotificationManagerStalenessTests.swift`
  (`supersededGenerationDeliversInformationalOnly`), which now use `eventually`. Batch 3 (`f72915f`)
  changed those waits; batch 4 (`f501235`) edited the §6 row immediately below without refreshing
  this one. **The row's `unmeasured` verdict is still correct** — no `TestClock` in
  `NotificationManagerTests`, and the staleness suite's `TestClock` only drives the engine, so the
  "host-loop test with injected `Clock`" was still never built. → **Fix now**: "after an untimed wait
  (a fixed sleep or a bounded poll)".

- **[R6-F15] R5-F1's new test carries dead instrumentation and an overclaiming comment.**
  `App/FocusBarTests/CompositionPersistenceTests.swift` —
  `SuspendingHistorySessionStoring.historyReads` is declared and incremented but asserted nowhere
  (`grep historyReads` returns only the declaration and the increment), although R5-F1's resolution
  asked specifically for "*asserts exactly one history read*"; `establishmentWrites == 1` is an
  acceptable substitute. Separately,
  `LaunchRestoreBoundaryOrderingTests.concurrentLaunchEstablishmentsEstablishTheBoundaryOnce`'s
  comment "*Exactly what `applicationDidFinishLaunching` does*" overstates: the test `await`s
  `wirePersistence` directly from the test body, so its synchronous prefix reaches
  `establishBoundaryIfNeeded()` **before** the launch-restore `Task` has ever been scheduled — the
  mirror image of production, where the restore `Task` is enqueued first. Both orders converge to one
  write, so the assertion holds; the claim of identity does not. → **Fix now**: assert
  `historyReads == 1` or delete the counter; narrow the comment.

### Not an issue (recorded so it is not re-filed)

- **§6's quoted journal-inclusive storage figure (2,331 B) did not reproduce.** Re-measured at
  **1,989–2,248 B** across runs (and 2,075 B in the review owner's own gate run). This is not drift:
  `spec.md` §6's own definition note predicts it — "SQLite sizes [the WAL/journal] by write-batch
  behaviour rather than by row content and checkpoints away". The governed figure, retained `.sqlite`
  growth, is stable at **802–811 B**. Raised by the review owner early in the round and closed by
  measurement. R5-F11 stands closed.

- **All 16 `docs/features/session-flow/tasks/t*.md` frontmatters read `status: "todo"` while
  `tracker.md` reports every task `done`.** Unchanged from round 5, where all three reviewers reached
  the same conclusion independently: uniform across all 16 and consistent with the repo-wide
  convention that `tracker.md` is canonical.

### Deferred (carried forward in `spec.md` §8, owner Andrii R)

- **[R2-F16]** `NotePromptModel.refresh()`'s unbounded per-session actor round-trip. Re-verified
  deferred-not-regressed: still one `enrichmentStore.noteResolutionStatus` round-trip per session
  past the boundary; `boundedEligibleSessions(from:)` is the AC-12 upgrade cutoff, not a scan bound.
  Unchanged since round 2.
- **[R2-F17]** `performEnrichmentWrite`'s nil-store guard returning `.saved`. Re-verified
  byte-identical and still unreachable in production (`applicationDidFinishLaunching` always threads
  `stores.enrichment` into `resolveLaunchStores`' coordinator, and `wirePersistence` uses that
  `existingCoordinator`). Unchanged since round 2.

## Verified clean / genuinely fixed (do not re-litigate in round 7)

- **29 mutations were applied and reverted by the test-adequacy reviewer**, each inside a single bash
  invocation, 25 of 29 scoped with `-only-testing:` — roughly 3.5 minutes total with a mutation live
  in the tree, to protect two concurrent readers. Final `git status --porcelain` empty and
  `git diff HEAD | wc -c` → **0**; independently re-confirmed by the review owner at
  `6e2073dd4dba1ca1b6b76e921f47294ceed19623` before adjudication.
- **R5-F1 is genuinely closed at the level it was filed**: rebuilding a second model in
  `wirePersistence` → `(boundaryStore.establishmentWrites → 2) == 1`, reproducing round 5's measured
  defect exactly; deleting the establish call → RED; reordering it after `restore()` → RED, boundary
  named the reconciled session. The concurrent-pair test round 5 demanded exists and discriminates.
- **R5-F3's threshold is now runtime-derived and rejects the exact substitution that defeated round
  4** — measured 15.0 pt against a 16.0 pt floor, with the 2 pt window recorded in `sad.md` §11 under
  a delete-don't-retune exit rule.
- **`SettingsWindowControllerTests`' 15 fixed 50 ms waits are NOT vacuous** — round 5 named them as
  suspects; mutation proved 5 tests RED (incl. `(commitCount → 2) == 1` and
  `failedCommitKeepsWindowOpen`). Round 5's "the remaining fail-loud sleeps stay" is correct here.
- **AC-level spot mutations, all RED**: AC-08 (fan-out during reconcile →
  `reconciledCompletionFiresNeitherNotifierNorSound`); AC-14 (`SessionStore.updateSessionTitle` body
  → `{}` → 2 adapter tests, so **R4-F3 stays closed**); AC-13 (wiping `StoredSessionNote` on re-record
  → `noteSurvivesReReconcile`, 3 issues); AC-12 skip permanence (4 tests); AC-07/AC-09 (`setDelegate`
  removed); AC-10 fresh-auth-check (caching the status → 2 tests).
- **R4-F10's leak re-measured and still closed on the production path**: `com.focusbar.app` deleted,
  unmutated full bundle run (471/74 ✔), domain re-read → "does not exist". The one pre-existing key
  found was restored exactly. (The *test*-path re-acquisition is R6-F3.)
- **Architecture boundaries hold**, re-verified independently by grep rather than inherited from
  round 5: `Packages/FocusCore/Sources` imports `Foundation` only; `import SwiftData` only under
  `Packages/FocusData` and the app target/tests; exactly three `ModelContainer(` constructions, all
  inside `AppComposition.makeStoreContainer`'s one on-disk/in-memory branch pair;
  `TimerEngine`/`FocusSession` untouched — spec §3's "no engine API changes" holds literally; every
  `store` mutation routes through `SessionPersistenceCoordinator`. ADR-0001 and ADR-0003 hold.
- **Concurrency is sound where it was re-examined**: R5-F5's chaining introduces **no self-await**
  (`chainedThrowing` awaits `task.value` before returning, and both reconcile sites sit outside the
  preceding block); no cycle between `pendingWrite`, `pendingWake` and `flushBeforeExit`;
  `NotificationManager.observe`'s `OSAllocatedUnfairLock` generation handling has no check-then-act
  across a suspension, and R5-F12's downgrade is computed with no suspension between the check and
  the token assignment; `establishBoundaryIfNeeded()`'s guard→assignment sequence is suspension-free,
  so the per-instance guard is genuinely atomic.
- **Security / privacy §6.1 clean.** Zero `os_log`/`Logger(`/`print(`/`NSLog`/`debugPrint`/`dump(` in
  `App/FocusBar` or either package's `Sources`; zero `URLSession`/`URLRequest`/`NWConnection`; the
  `UserDefaults` boundary marker holds one `Bool` and one `UUID`, no free text; no second storage
  location.
- **Input bounds re-verified independently.** AC-02: `FocusPickerModel.title`'s `didSet` caps at 200
  with no re-entry. AC-12: `NotePromptView`'s `.onChange(of: text)` plus `NotePromptModel.submit`'s
  trim-then-`prefix`. AC-04/AC-05: `SessionEnrichmentStore.recordTaskName`'s `overflow = (rows.count
  + 1) - 20` evicts exactly one at the boundary, dedup and removal via `caseInsensitiveCompare`.
- **R4-F12 holds**: the durability gate precedes the operation and `.storeNotDurable` / `.failed` /
  `.saved` are correctly distinguished.
- **`eventually` adoption grew from 2 to 11 call sites**; 140 `Task.sleep` calls remain repo-wide.

## Resolution

All 15 findings resolved via `AskUserQuestion` (Andrii R, 2026-09-20) across two grouped calls of
four questions each: **all 15 resolved "Fix now"** — R6-F1 with both the `FocusData` adapter ordering
test and an app-bundle test over a real on-disk `SessionStore`; R6-F2/F3/F4 structurally, with
`completeLaunchWiring` taking `LaunchRestore` whole and every defaulted parameter in the cluster made
non-defaulted so each revert is a compile error; R6-F5/F8 with a separate control manager as the
barrier and identity assertions replacing counts, **plus a sweep of all 11 `eventually` call sites**
for the same shape; R6-F6/F7 with real tests for both AC coverage holes, the Skip click also arming
its own debt's exit condition; R6-F9/F10/F11 in full **plus a grep sweep for every other file quoting
each corrected claim**; R6-F12 with the artifacts updated **and "the artifact sweep runs after the
last code batch" made an explicit ordered step in the fix plan**; and R6-F13/F14/F15 in full.
**None deferred, none dismissed.** R2-F16 and R2-F17 remain deferred, unchanged.

**One process change was agreed beyond the findings**: add a written doc-honesty step to `CLAUDE.md`
— a fix commit touching a symbol must re-read every comment inside that symbol and grep for every
other file quoting it, and the artifact sweep must run strictly after the last code batch. Three
rounds of review findings become a checklist.

## Gate

**CHANGES REQUESTED** — all findings return to `implement`. Priority:

1. **R6-F1** — the only finding whose regression would silently disable a shipped feature outright
   (the note prompt never offering again), and it is unguarded by the entire 622-test gate.
2. **R6-F2, R6-F3, R6-F4** — the defaulted-parameter cluster: three one-token reverts that restore
   round-4/round-5 defects with the gate green, one of them proven to write a test UUID into the
   shipped app's preference domain.
3. **R6-F6, R6-F7** — two stage-1 AC coverage holes, both deletable green.
4. **R6-F5, R6-F8** — a test round 5's own fix made unfailable, and its sibling sampling race.
5. **R6-F9, R6-F10, R6-F11, R6-F12** — four artifacts asserting what the code disproves, two of them
   introduced by the previous round's fix for exactly that class.
6. **R6-F13, R6-F14, R6-F15** — the unpinned banner copy, the stale §6 justification, the dead
   counter.

Re-review the changed surface afterward — **round 7**, filed as `review-<date>-round7.md`.

Positive signal, stated plainly and with the evidence behind it. **The gate is stable for a second
round**: 16 of 17 clean-tree runs green, three of them under a load average of 64.5 on a 12-core
host with no measurable slowdown — and the one red is reported unattributed rather than dressed up,
because the reviewer lost the test name. **The artifact chain has now survived six full rounds
intact.** Round 5's fix pass closed 11 of 16 findings with executed proof, converted `eventually`
adoption from 2 sites to 11, vindicated a class round 5 had only suspected
(`SettingsWindowControllerTests`), and closed R5-F14 with a compile error — the strongest form of
fix available. Nine round-5 fixes were mutation-proven RED. R4-F3, R4-F10 and R4-F12 all re-verified
closed under mutation.

The pattern still to break has sharpened into something more specific than "documentation drift", and
naming it precisely is this round's main contribution. **Two of this round's findings were introduced
by the fix for the previous round's instance of the same class**: R5-F8 corrected a doc describing a
banner that did not exist and added a sentence describing storage that does not happen (R6-F10);
R5-F1 replaced a comment asserting an unprovided guarantee with a comment asserting a guarantee the
*signature* does not provide (R6-F2). A third, R6-F12, is round 5's own carried instruction going
unexecuted — the artifact batch ran before the code batch for the second round running. Round 4 made
it mandatory to quote the failing assertion and name its production call site. Round 5 added: re-read
every comment in the changed symbol and grep for quoting files. **Round 6 adds the missing one: when
a fix rewrites a doc, the rewritten text needs the same RED-on-reversion standard as code — state
only what an executable check or a named call site can back, and prefer a compile error to a
sentence.** R5-F14 is the model: it made a revert impossible rather than describing why it would be
bad. R6-F2 sits one parameter below it and describes instead.

Three process notes carried forward. **The deletion test is only trustworthy when executed** — this
round it again overturned static judgement, proving R5-F5's and R5-F1's production changes unpinned
while a reading pass had recorded the latter closed. **A reviewer disagreement is settled by reading
the code, not by majority** — three disagreements this round, all resolved against source by the
review owner, and in one case (R6-F4) the finding survived at a *lower* severity than filed, which is
as important to record as an upheld one. And **a debt entry needs an exit condition that can actually
fire**: R6-F7's `sad.md` §11 entry names one (`findAllButtons` returning 2) that is asserted nowhere,
so the debt it documents can never announce that it has been paid.
