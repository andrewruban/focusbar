# Review — session-flow — round 12 — 2026-09-25

**Verdict: CHANGES REQUESTED**

| | |
|---|---|
| Scope | `git diff e9f07ab7..HEAD` on `sdd/session-flow` at `2d99a7f` — round 12, re-reviewing the whole feature diff after the round-11 fix pass (`329eb57..2d99a7f`, five commits: `83cc612`, `d7a87a1`, `edbb6e9`, `96116de`, `2d99a7f`, each read individually) |
| Diff stat (whole feature) | 106 files, 13,185 insertions / 357 deletions (82 commits); round-11 fix pass 12 files, +633 / −50 |
| Reviewers | three clean-context `sdd:reviewer` passes (opus, parallel, independent): (1) stage-1 §4 US + §5 AC trace, per-finding verdicts on R11-F1…F8, and an attempt to break R11-F5's AC-09 argument; (2) stage-2 quality/concurrency/design/doc-honesty; (3) test adequacy — **63 mutations executed** in an isolated worktree, plus three probe tests and flake-rate runs of the three new timing/pixel-sensitive tests |
| Baseline read | `spec.md` §4/§5/§6/§6.1/§7/§8, `sad.md` (+ `target_surfaces: [desktop-app]`, rewritten Flow 1/Flow 2, §11), all Accepted `adr/`, `data-model.md`, `migrations/`, `contracts/`, `tasks.json`, `tasks/`, `CONTEXT.md`, `CLAUDE.md`, `docs/features/timer-core/contracts/public-api.md`, the round-11 record |
| Gate | `make vet` → exit 0 (1.6 s); `make test` → exit 0 (32.5 s wall; main tree, stage-1 run). **FocusCore 89 / 16 · FocusData 63 / 12 · app bundle 500 / 75** — all green (app count from the xcresult bundle). 500 = 495 + 2 (`83cc612`) + 1 (`d7a87a1`) + 1 (`edbb6e9`) + 1 (`96116de`), matching each commit's gate line; the only removed `@Test`, `authorizedReportsNoDeclinedNotice`, was renamed and parameterized as `undeniedStatusReportsNoDeclinedNotice(status:)` |
| Gate stability | **Clean-tree runs: app bundle 5/5 green** (stage-1 1/1; test-adequacy 4/4, one after all mutants; 20.45–20.84 s), packages 4/4. **Flake rates, each test alone, one process per run: `displayedIntentDrawsItsText` 10/10, `staleTapDuringAnInFlightWriteIsANoOp` 10/10, `tapBeforeTheObservationsClearHasRunIsANoOp` 10/10** — 0 % each |
| NFR §6 | Not re-measured (no measured path changed); round-7 values stand. Notification delivery still honestly **unmeasured** |
| Isolation proof | Worktree at `2d99a7f` in the session scratchpad, own DerivedData and SwiftPM scratch path; every mutant a verified single-match replacement under `caffeinate -i timeout -s KILL 600`, restored with `git checkout --` (63/63 mutants and 9/9 probe runs "restore: clean"). Defaults export, the 9 `default.store*` files under `~/Library` and the container store's size/mtime identical before and after. Worktree removed clean; main tree porcelain empty at `2d99a7f`; the locked worktree at `c73f320` untouched. **Disclosed slip:** the test-adequacy agent's first `xcodegen generate` ran in the main tree (a failed `cd` in the shell wrapper), regenerating the gitignored `FocusBar.xcodeproj` from the same `project.yml` at the same HEAD; porcelain unaffected |

## Trace summary

**No user story and no acceptance criterion has dropped out of the artifact chain — the twelfth
consecutive intact round.** All 7 §4 user stories have ≥1 AC and ≥1 `sad.md` §6 flow; all 16 §5 ACs
(AC-01…AC-15 incl. AC-07b) appear in `tasks.json`, reach production code, and all 16 tasks are `done`.
UI ACs reach ui tasks with view/hosted tests (T9 AC-01–04 — AC-01 now also pixel-tested, T10
AC-12/13, T11 AC-05, T12 AC-10/11). No AC is marked `added-by-fix`.

**R11-F5's AC-09 argument holds.** Two reviewers traced it independently and found no path by which a
valid tap is rejected or a stale tap accepted at HEAD: every `owedWriteGeneration` bump in
`attach(to:)` is paired with a chained `Task` that always sets `fannedOutWriteGeneration`, whatever the
write's outcome; fan-outs run in chain order; controlled reconciles return before either counter
moves; the token is armed only after its own fan-out; "both gaps end in a clear" is true. What remains
is that two of the properties that argument rests on are pinned by no test (R12-F1, R12-F2), one test
cannot show it entered the window it names (R12-F4), and the delivery side still ships buttons the tap
side now rejects (R12-F8).

## Round-11 per-finding verdicts

| # | Verdict | Evidence |
|---|---|---|
| R11-F1 | **CLOSED** | `overtimeKeepsTheIntentDisplayed(source:)` (typed, inherited). SC-noOvertimeIntent RED full-bundle; SC-overtimeToPaused, SC-intentOnlyFocus RED |
| R11-F2 | **CLOSED** — strength gap R12-F3 | `displayedIntentDrawsItsText`: same-intent control required first, then different equal-length names must differ. CV-noIntentText, CV-hidden, CV-clear RED; CV-firstChar, CV-narrowFrame GREEN |
| R11-F3 | **CLOSED** | `delegateEntryTapIssuesItsOwnCommand(tap:)` over Convert, Finish, Start Break through `fakeCenter.delegate as? NotificationManager`, each `try #require`-ing the completion. TAP-hardFinish, TAP-convertToFinish, TAP-finishToConvert, TAP-startNextToConvert RED |
| R11-F4 | **CLOSED** | `undeniedStatusReportsNoDeclinedNotice(status:)` over `.authorized`/`.notDetermined`/`.provisional`. NSSM-declinedNotAuth, NSSM-provisional, NSSM-notDetermined RED |
| R11-F5 | **CLOSED-WITH-NEW-DEFECT** (R12-F1, F2, F4, F5, F6, F7; R12-F8 is its delivery-side sibling) | The gate as specified; seam read-only; ADR-0001/0003 honoured; generation guards on clear and arm unchanged, so R4-F13/F8's ordering holds. F5-wire, F5-noGenGate, F5-noFanOutGate, F5-noStartedMark, F5-noFannedOut, F5-alwaysFalse, F5-alwaysTrue, F5-nilRejects RED. F5-lateCapture and VAL-fanOnlyOnLanded GREEN (R12-F1/F2); the doc sweep missed the T5 planning artifacts (R12-F7) |
| R11-F6 | **CLOSED** | `sad.md` §11, `receiveTappedAction`'s doc and `spec.md` §8 state the residual as the delegate's one statement; `willPresent` named; cited tests exist; the self-contradiction is gone |
| R11-F7 | **CLOSED** | `soundToPlayIsNilForEveryCommand`'s doc matches `SoundPlayer.observe`'s `guard` |
| R11-F8 | **CLOSED** (record-only) | Corrected in the round-11 record; history not rewritten |

**7 closed, 1 closed-with-new-defect, 0 partially closed, 0 not closed.**

## Findings and resolutions

All 8 findings resolved with the user (Andrii R) via `AskUserQuestion`, 2026-09-25, in one grouped call
of three questions. **All resolved "Fix now"; none deferred, none dismissed.** Citations by symbol.
Reviewer cross-references: S1 = stage-1, S2 = stage-2, T = test adequacy.

### Group A — Test strength around R11-F5 and R11-F2

- **[R12-F1] The fan-out generation `attach(to:)` captures synchronously is pinned by nothing;
  reading it late reopens R11-F5's window through the arming path.** (T.) AC-09.
  `SessionPersistenceCoordinator.attach(to:)`'s `let fanOutGeneration` / `self.fannedOutWriteGeneration = fanOutGeneration`.
  **Executed:** F5-lateCapture (`= self.owedWriteGeneration` inside the `Task`) → full bundle green.
  `staleTapDuringAnInFlightWriteIsANoOp` sets the write delay only after A's token is armed, so the
  first later fan-out clears it regardless. Regression consequence: A's live-completion write is slow;
  the Engineer starts the break, stops, starts B and ends it early while it is in flight; A's fan-out
  arms A's token with B's writes queued behind it; the late read reports nothing pending, and A's
  "Start Break" starts B's break. **Fix now:** the reviewer's probe
  `staleTokenArmedWhileLaterWritesAreQueuedIsANoOp` — `setWriteDelay` before the tick; tick,
  `startNext()`, `cancel()`, `start(… "session B")`, `endFocus()`; wait for the token; tap `startNext`
  through the installed delegate; expect `.awaitingNext(.shortBreak)`. Green 5/5 on correct code, RED
  under F5-lateCapture.

- **[R12-F2] No test taps a notification while the session store is failing.** (T.) AC-07.
  `fannedOutWriteGeneration`'s doc says every owed write "is fanned out exactly once … whatever the
  write's outcome", backed by nothing. **Executed:** VAL-fanOnlyOnLanded (set the counter only
  `if transitionWriteLanded`) → green. Regression consequence: in the "can't be saved" degraded state
  every notification button silently does nothing, because the gate never reopens. **Fix now:** the
  probe `currentTapWorksWhileTheStoreIsFailing` — `setShouldThrowOnWrite(true)`, a live completion to
  `.awaitingNext(.shortBreak)`, wait for the token, tap `startNext` through the delegate, expect
  `.breakRunning`. Green 5/5, RED under the mutant.

- **[R12-F3] The pixel test proves some glyph depends on the intent, not that the name is drawn.**
  (T.) AC-01. `PopoverViewDisplayedIntentTests.displayedIntentDrawsItsText`'s two names differ at the
  first glyph. **Executed:** CV-firstChar (`prefix(1)`) and CV-narrowFrame (`.frame(maxWidth: 28)`,
  tail-truncating to about "de…") → green. **Fix now:** add a pair differing only in the LAST
  character ("deep-work block" / "deep-work blocs") at the same size, expecting different pixels — the
  probe `intentDrawsItsLastCharacter`, green 5/5, RED under both mutants.

- **[R12-F4] `staleTapDuringAnInFlightWriteIsANoOp` cannot show it entered the window it names.**
  (S2.) AC-09. Nothing suspends between `setWriteDelay` and
  `try #require(… currentActionableNotificationID == staleID, "sanity: the writes are still in flight …")`,
  so no chained write has even started — the check passes at any delay and its message is not what it
  checks. What holds the window open is the tap's hop running before the first 500 ms write ends; on a
  host stalled past that, the cancel's fan-out clears A's token first and the test passes vacuously
  under a regression. **Fix now:** after `awaitCallback` returns, `#expect(coordinator.hasTransitionAwaitingFanOut, …)`
  (the tap landed inside the window); reword the precondition to "no chained write has run yet".

### Group B — Delivery-side sibling of R11-F5 (behaviour change)

- **[R12-F8] A completion notification ships live buttons while a later transition is already
  awaiting fan-out.** (T, observed; resolved as a finding.) AC-07, AC-09.
  `NotificationManager.handleLiveCompletion` downgrades to informational only when a newer `observe`
  has run (`!isCurrentGeneration`), not when `transitionFanOut?.hasTransitionAwaitingFanOut` is true. In
  R12-F1's scenario the Engineer already acted, the notification still offers "Start Break", and the
  tap is correctly rejected — the dead buttons R5-F12 chose informational copy to avoid.
  **Fix now:** treat a pending fan-out like a superseded generation in `handleLiveCompletion` —
  informational request, no token armed — with a held-write test that expects the informational
  category.

### Group C — Doc honesty (final batch)

- **[R12-F5] `observationGeneration`'s doc says the coordinator calls `observe` off the main actor;
  R11-F5's docs now rest on the opposite.** (S1, S2; pre-existing sentence, now load-bearing.)
  `SessionPersistenceCoordinator.attach(to:)` calls every observer inside its `@MainActor` chained
  `Task`, and every test calls `observe` from a `@MainActor` suite. `newestStartedObservationGeneration`'s
  doc points at `observationGeneration`'s and describes the gap as "a tap handled in the same main-actor
  turn". **Fix now:** say `observe` is `nonisolated` so it can be registered as a plain closure, is
  called from the coordinator's main-actor chained `Task`, and spawns a `Task` that runs later; re-read
  the rest of the paragraph per `CLAUDE.md`.

- **[R12-F6] `fannedOutWriteGeneration`'s doc: the counters differ "exactly while some transition has
  changed `controller.state` but not yet reached the observers".** (S2.) A restore/wake reconcile
  changes `controller.state` and never reaches the observers, but `attach(to:)`'s closure returns on
  `isApplyingControlledReconcile` before the bump, so the counters stay equal. **Fix now:** narrow it to
  write-owing transitions, naming the controlled-reconcile exclusion.

- **[R12-F7] The R11-F5 sweep missed the T5 planning artifacts.** (S1.)
  `docs/features/session-flow/tasks/t5-notification-manager-staleness.md` ("a session-id check on the
  delegate callback — a tapped action whose originating session id no longer matches the current
  session") and `tasks.json` T5's `dod` ("a tap on a stale session id is a no-op"). `2d99a7f`'s message
  says every quoting file was grepped. **Fix now:** restate both as the staleness-token check plus the
  no-transition-in-flight condition, citing `sad.md` §6 Flow 2.

  **Fix now** (F5, F6, F7) as one batch **strictly after the last code batch**, per `CLAUDE.md`: re-read
  every comment in each touched symbol (incl. `handleLiveCompletion`'s after R12-F8), grep for every
  file quoting each claim — `tasks/`, `tasks.json`, `sad.md`, `spec.md`, test docs, user docs — and
  state only what a named test or call site backs.

### Deferred (carried forward in `spec.md` §8, owner Andrii R)

- **[R2-F16]** `NotePromptModel.refresh()`'s per-session actor round-trip — unchanged.
- **Focus-picker start-button binding** (R9-F9 residual) — `sad.md` §11 / spec §8.
- **The notification-center delegate methods' bodies** (R10-F1 residual, wording per R11-F6) —
  `sad.md` §11 / spec §8.

### Observed, not filed

- **F5-plainAssign** (`max` → plain assignment) → green, equivalent: `observe` is only called from the
  coordinator's main-actor fan-out, so `run`'s `Task`s start in generation order. `max` is defensive.
- **F5-fannedAfterLoop** → green, equivalent: no suspension between the loop and the assignment.
- **F5-markAfterClear** → green, equivalent: the clear runs before the permission await.
- **VAL-reconcileBump** (an inserted bump with no fan-out) → green; not a one-token change, and a valid
  snapshot reconciles `.overtime`/`.awaitingNext` into the same case, so production has no such door.
- **NSSM-initDenied** → green: affects only the value before `refresh()` runs.
- **CV-caption** → green: cosmetic. **NM-breakBody** → green: body copy unspecified; titles and
  categories pinned.
- **NPM-noTrim / NPM-emptyNotNil** → green: unreachable — `NotePromptView`'s Save is disabled for
  trimmed-empty text.
- **NPM-resolvedDefault** → green: recorded in round 11 as a spec question.
- `undeniedStatusReportsNoDeclinedNotice`'s doc says "widening the test to `!= .authorized`"; the
  mutant widens `isNotificationPermissionDeclined`, not the test — ambiguous rather than false; fold
  into the doc batch.

## Verified clean / genuinely fixed (do not re-litigate in round 13)

- **63 mutations executed**: 48 RED, 1 compile error (SND-glassPop), 14 GREEN (F5-lateCapture,
  VAL-fanOnlyOnLanded, CV-firstChar, CV-narrowFrame → filed; 10 observed above). Every round-11 filed
  survivor is RED against the full bundle. Notification category/actionability, permission options,
  sound selection and names, note-prompt bounds, recent-task history ordering/cap/dedupe, mute
  persistence, and the settings remove/refresh paths all RED under single-token mutants.
- **R11-F5 gate design**: the seam is one read-only `Bool` (`TransitionFanOutTracking`); the notifier
  never names the coordinator type and has no write path; `weak` reference, no retain cycle; binding
  the token to `controller.state` would not work (A and B both sit in `.awaitingNext(.shortBreak)`),
  so the second counter is justified. Isolation of every new property correct under Swift 6.
- **New tests**: `tapBeforeTheObservationsClearHasRunIsANoOp`'s ordering is guaranteed (`@MainActor`
  suite, no await between `observe` and the tap); `displayedIntentDrawsItsText` compares within one
  process with no golden image, so host scale/appearance/font smoothing cannot differ between renders;
  no `!`, `try!`, `as!`, `fatalError` or bare-continuation wait added.
- **Doc sweep `2d99a7f`**: `sad.md` Flow 1/Flow 2/§11, `spec.md` §8, `receiveTappedAction`'s,
  `willPresent`'s, `wireNotificationAndSound`'s docs, the `SessionFlowIntegrationTests` header and
  `soundToPlayIsNilForEveryCommand`'s doc all match the code; every cited test exists; user docs agree.
- **Boundaries, contracts, privacy**: nothing under `Packages/` or `project.yml` changed;
  `FocusCore/Sources` imports `Foundation` only; `import SwiftData` in the app only in
  `FocusBarApp.swift`; no `.xcodeproj` in git; every store write via the coordinator; no logging,
  network, `UserDefaults` or default store added.

## Resolution

All findings resolved via `AskUserQuestion` (Andrii R, 2026-09-25), one grouped call of three
questions: **R12-F1/F2/F3/F4 "Fix all now"**; **R12-F8 "Fix now"**; **R12-F5/F6/F7 "Fix all, last
batch"**. **None deferred, none dismissed.**

## Gate

**CHANGES REQUESTED** — all findings return to `implement`. Order (the doc batch must be last):

1. **R12-F8** — the behaviour change first, so every later test runs against the final delivery rule.
2. **R12-F1, R12-F2, R12-F4** — the tests around the gate, each failing under its mutant
   (F5-lateCapture, VAL-fanOnlyOnLanded) or, for F4, asserting it entered the window.
3. **R12-F3** — the last-character pixel pair (CV-firstChar, CV-narrowFrame).
4. **R12-F5, R12-F6, R12-F7** — the artifact sweep, **after** everything above, with the quoting-file
   grep across `tasks/`, `tasks.json`, `sad.md`, `spec.md`, test and user docs.

Re-review the changed surface afterward — **round 13**, filed as `review-<date>-round13.md`.

The positive signal, with its evidence: **the gate is stable for an eighth round** (5/5 app, 4/4
package clean runs; the three new sensitive tests 0 % flaky over 10 runs each); **the artifact chain is
intact for a twelfth**; every round-11 survivor is RED against the full bundle; and two independent
traces found R11-F5's gate correct at HEAD.

The pattern, stated precisely. **Round 11 pinned what the new mechanism *does*; round 12's survivors are
the invariants it *relies on*** — the counter captured at the state change, the fan-out owed whatever
the write's outcome, the whole name rather than its first glyph — and the one adjacent rule it did not
extend (delivery still arms buttons the tap now rejects). **Round 12's addition to the rule**: when a fix
rests on an invariant stated in a doc ("captured synchronously", "whatever the outcome", "exactly
while"), each such phrase needs a test that fails when it stops being true — and a guard added on one
side of a pair (tap) is checked against its twin (delivery).
