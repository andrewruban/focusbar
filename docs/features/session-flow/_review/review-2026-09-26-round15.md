# Review — session-flow — round 15 — 2026-09-26

**Verdict: CHANGES REQUESTED** (stage 2 only — **no stage-1 / AC finding**, third round running)

| | |
|---|---|
| Scope | `git diff a5f56084..HEAD` on `sdd/session-flow` at `fe34002` — round 15, re-reviewing the whole feature diff after the round-14 fix pass (`4098eb5..fe34002`, two commits: `971fd68`, `fe34002`, each read individually) |
| Diff stat (whole feature) | 109 files, 14,165 insertions / 357 deletions (91 commits); round-14 fix pass 6 files, +292 / −18 (incl. the round-14 record) |
| Reviewers | three clean-context `sdd:reviewer` passes (opus, parallel, independent): (1) stage-1 §4 US + §5 AC trace, per-finding verdicts on round 14, and the gate; (2) stage-2 quality/concurrency/boundaries/doc honesty (read-only, nothing executed); (3) test adequacy — **20 full-bundle mutants + 4 suite-scoped probe runs executed** in an isolated worktree, 5 clean full-bundle runs, 20 single-test flake runs |
| Baseline read | `spec.md` §4/§5/§6/§8, `sad.md` (+ `target_surfaces: [desktop-app]`, Flow 1/Flow 2, §11), all Accepted `adr/`, `data-model.md`, `contracts/`, `tasks.json`, `tasks/`, `tracker.md`, `CONTEXT.md`, `CLAUDE.md`, `docs/features/timer-core/contracts/public-api.md`, the round-14 record |
| Gate | `make vet` → exit 0; `make test` → exit 0 (42 s wall; app `xcodebuild test` phase 30.7 s; main tree, stage-1 run). **FocusCore 89 / 16 · FocusData 63 / 12 · app bundle 506 / 75** — all green (598 runs incl. 28 parameterized tests / 120 cases; from the xcresult bundle). 506 = 505 + 1 (`971fd68`: `transitionDuringTheAddLeavesNoStaleToken`) + 0 (`fe34002`) |
| Gate stability | **Clean-tree runs: app bundle 6/6 green** (stage-1 1/1; test-adequacy 5/5 in the worktree — 44.7 s cold incl. build, then 29.1 / 29.4 / 28.7 / 31.1 s; Swift Testing 24.2–25.0 s). **Flake rates, each test alone, one process per run: `transitionDuringTheAddLeavesNoStaleToken` 10/10, `fanOutPendingDuringTheAuthorizationCheckDowngrades` 5/5, `staleTapDuringAnInFlightWriteIsANoOp` 5/5** — 20/20, 0 %; every xcresult checked to contain exactly one test case |
| NFR §6 | Not re-measured (no measured path changed); round-7 values stand. Notification delivery still honestly **unmeasured** |
| Isolation proof | Worktree detached at `fe34002` in the session scratchpad; every `xcodegen`/`xcodebuild` call through a script that `cd`s into it and aborts unless `pwd -P` and `git rev-parse --show-toplevel` equal the worktree, with its own `-derivedDataPath` and `-clonedSourcePackagesDirPath`. Every mutant an asserted single-match replacement under `caffeinate … timeout -s KILL 600`, restored with `git checkout -- .` and an asserted empty porcelain. The 9 `default.store*` files under `~/Library` (incl. the `com.focusbar.app` container store) and the `defaults export` md5s for `com.focusbar.app` / `com.focusbar.app.tests` byte-identical before and after. Worktree removed; main tree porcelain empty at `fe34002`; the locked worktree at `270d284` untouched. **Host caveat:** idle/maintenance sleep mid-session inflated three mutant runs' wall time (NM8-hoist 129 s, F5-noGenGate 595 s, TAP-idGate 1012 s); their Swift Testing durations were normal (~25 s) and each failed at its expected assertion. The flake runs were in full wake |

## Trace summary

**No user story and no acceptance criterion has dropped out of the artifact chain — the fifteenth
consecutive intact round.** All 7 §4 user stories have ≥1 AC and ≥1 `sad.md` §6 flow (US-04 through
Flow 1's parallel sound step); all 16 §5 ACs (AC-01…AC-15 incl. AC-07b) appear in `tasks.json`, reach
production code and ≥1 test, and all 16 tasks are `done` in `tracker.md`. UI ACs reach ui tasks with
view/hosted tests (T9 AC-01–04, T10 AC-12/13, T11 AC-05, T12 AC-10/11). No AC is marked
`added-by-fix`. The round-14 fix pass changed comments (`FocusBarApp.swift`, `NotificationManager.swift`),
two test files, `sad.md` and the round-14 record only — no production behaviour, spec, task, ADR,
contract, data-model or `Packages/` file.

## Round-14 per-finding verdicts

| # | Verdict | Evidence |
|---|---|---|
| R14-T1(a) | **CLOSED** | The inline comment above `notifier.transitionFanOut = coordinator` in `AppComposition.wireNotificationAndSound` now says a completion in the write window is not downgraded, ships live buttons, and its tap too dispatches against the new state. **Executed:** TF-unwire → RED 503/506, exactly `staleTapDuringAnInFlightWriteIsANoOp` (`.breakRunning`, then token nil vs `staleID`), `completionDeliveredBehindAPendingTransitionIsInformational` (category `awaitingBreak`, token armed), `tapOnACompletionFannedOutBehindLaterCommandsIsANoOp` (`.breakRunning`). Every clause matches |
| R14-T1(b) | **CLOSED** | The `SessionFlowIntegrationTests` header lists the stale-tap test and "both users of the `completionFannedOutBehindLaterCommands` setup" as failing without the assignment — the TF-unwire REDs. `currentTapWorksWhileTheStoreIsFailing` is stated to pass without it (TF-unwire GREEN) and credited with the gate reopening after a failed write (**executed:** VAL-fanOnlyOnLanded RED on it) |
| R14-T1(c) | **CLOSED** | `sad.md` Flow 2 says "The two integration tests pinned above" — exactly the stale-tap and delivery tests, both carrying guard-identifying checks; the long line is rewrapped. The new arm-before-post sentence names a test that exists and is RED under NM-armAfterAdd |
| R14-T2 | **CLOSED-WITH-NEW-DEFECT → R15-S1** | `transitionDuringTheAddLeavesNoStaleToken` + `AddHoldingNotificationCentering`. **Executed:** NM-armAfterAdd RED 505/506, only the new test ("…got Optional(…), the superseded notification's id"). Defeat attempts: FAKE-noHold RED at the held-add sanity `#require` (~2 s, bounded), also combined with NM-armAfterAdd — never a false green; NM-clearNoop RED (4, incl. the new test). The waits are bounded `eventually`s, not fixed sleeps. The arm-site comment is accurate — but the R5-F12 headline in the same method was left unscoped (R15-S1), and the test's "clear has run" proxy rests on an ordering nothing pins (R15-T1) |
| Batch order | **CLOSED** | `971fd68` (test + arm-site comment) → `fe34002` (comments, test header, `sad.md` only). No line-number citations added in `4098eb5..HEAD` |

**4 closed, 1 closed-with-new-defect (R14-T2).**

## Findings and resolutions

All findings (three reviewer reports, merged) were resolved with the user (Andrii R) via
`AskUserQuestion`, 2026-09-26, in one grouped call of three questions. **Both filed findings and both
optional hardenings resolved "Fix now"; none deferred, none dismissed.** Citations by symbol. Reviewer
cross-references: S = stage-1, Q = stage-2, T = test adequacy.

### Group A — One more suspension point nothing pins

- **[R15-T1] Nothing pins that `NotificationManager.run(_:generation:)` clears the token *before*
  `await requestPermissionIfNeeded()`.** (T; stage-2, low; pre-existing — outside the round-14 diff.)
  AC-09. **Executed:** NM-clearAfterPermission (move `self.clearStaleTokenIfCurrent(generation:)` below
  `await self.requestPermissionIfNeeded()`) → full bundle GREEN 506/506. `observe`'s doc says the token
  is invalidated "FIRST"; nothing checks it, because no fake's `requestAuthorization` suspends.
  **Executed (control):** NM-clearAfterPermission + NM-armAfterAdd → RED at the new test's final
  `#expect`, so R14-T2's catch does not depend on this ordering *today* — only because the fake's
  permission request never suspends; the new test's `permissionRequestCount == 1` precondition is
  nonetheless its proxy for "the clear has run", which is this same ordering. Reasoned, not executed:
  in production `requestAuthorization` is an XPC suspension on the first manual focus start; with the
  clear moved after it, `newestStartedObservationGeneration` is already current and no fan-out is
  pending, so a stale tap in that window passes all three guards in `handleTappedAction` and dispatches
  against a `.focus` state, where the engine is expected to no-op — hence low. Same "when is it read,
  across which suspension" class as R13-T1 and R14-T2, at the one `await` in `run` neither round looked
  at.
  **Fix now:** a fake (extend `AddHoldingNotificationCentering` or a sibling, reusing the suite's
  suspend-then-release convention) whose `requestAuthorization` can be held; a test that arms a token,
  observes a `.command` transition to `.focus` that requests permission, waits (bounded `eventually`)
  for the permission request to be held, then `#expect`s the token is `nil` while it is held (or that a
  stale tap is rejected in that window), then releases. It must be RED under NM-clearAfterPermission and
  green on correct code. State the clear-before-permission ordering at the clear site in `run`, citing
  the test.

### Group B — The R14-T2 test, hardened

- **[R15-O2] `transitionDuringTheAddLeavesNoStaleToken` does not require the token armed before the
  transition.** (T, observed; user chose to fold in.) **Executed:** NM-dropArm → the new test stays
  GREEN (16 other tests catch it). **Fix now:** `try #require(sut.currentActionableNotificationID != nil, …)`
  right after the held-add require, so the test is self-contained and NM-armAfterAdd fails with a
  message naming the ordering.
- **[R15-O1] The test pins the literal order through a path production never takes.** (T, Q observed;
  user chose to fold in.) It calls `handleLiveCompletion` directly with `generation: nil`, where the
  round-14 probe drove `observe(.awaitingNext(next: .shortBreak), nil, .timer)`. A nil generation is
  "current" by contract, so the test also fails a legitimate refactor that re-reads `isCurrent` after
  the add. **Executed:** NM-armAfterAddReread RED on the direct-call test (runs 4, 13);
  PROBE-viaObserve GREEN on correct code, RED under NM-armAfterAdd, GREEN under NM-armAfterAddReread.
  **Fix now:** drive the test through `observe(… .timer)` with a real generation; keep it RED under
  NM-armAfterAdd. Its failure text ("the superseded notification's id") then fits.

### Group C — The doc claim R14-T2 made false (last batch)

- **[R15-S1] `handleLiveCompletion`'s R5-F12 headline is unscoped, and R14-T2's paragraph in the same
  method describes where it is false.** (S; Q observed the same case and judged it not worth filing;
  stage-2, low, doc honesty — the recurring class.) AC-07, AC-09. "A superseded notification delivers
  INFORMATIONAL copy, not dead buttons" — but a notification superseded while `center.add` is in flight
  was read as current, is posted actionable, and its token is cleared by the transition's own
  `observe` Task, so its buttons are rejected by `handleTappedAction`'s id guard. The behaviour is
  correct for AC-09 and the window is inherent; only the claim is wrong. `observe`'s doc is already
  scoped ("once `handleLiveCompletion` has its authorization answer") and needs no change. Reasoned
  from code; `transitionDuringTheAddLeavesNoStaleToken` posts `awaitingBreak` in exactly this case but
  asserts only the count and the token.
  **Fix now:** (a) test side, with Group B: `#expect` the posted request's category is
  `session-flow.awaitingBreak`, so the residual is asserted, not only described; (b) doc side, last
  batch: scope the headline to a notification found superseded when `isCurrent` is read, and name the
  during-add residual (buttons posted, token cleared, tap a no-op), citing the test; optionally one
  clause in `sad.md` Flow 2's R14-T2 sentence.

### Observed, not filed

- **An early failure in the new test leaks the delivery `Task`** suspended on a never-resumed
  continuation (held by the fake) — a leak, not a hang or a false green. `OrderControllableNotificationCentering`
  has the same pattern. A regression that posts twice would strand `await delivery.value` until the
  suite's 1-minute `.timeLimit` — slow, never a false green. (Q, T, S.)
- **If `center.add` throws, the token stays armed for a notification never posted** — a consequence of
  arming before the post. Harmless: a fresh UUID no tap can match, cleared by the next `observe`. (Q.)
- **NM-armUncond (`if isActionable {`) is an equivalent mutant**: the downgrade already sets
  `isActionable = false` whenever `!isCurrent`. (T, executed GREEN.)
- **F5-lateCapture is now caught at the helper's `hasTransitionAwaitingFanOut` sanity `#require`**,
  not the behavioural `#expect`s; round 13 showed it still RED with that require deleted. (T.)
- **`fe34002`'s message quotes TF-unwire as "502/505"** (the round-14 count); at HEAD it is 503/506,
  same three tests. Commit history — nothing to fix. (T.)
- **`971fd68` bundles the round-14 record into a test commit** — does not affect batch order. (S.)
- Task-file frontmatters still `status: "todo"` vs `tracker.md` all `done` — unchanged since round 13.

### Deferred (carried forward in `spec.md` §8, owner Andrii R)

- **[R2-F16]** `NotePromptModel.refresh()`'s per-session actor round-trip — unchanged.
- **Focus-picker start-button binding** (R9-F9 residual) — `sad.md` §11 / spec §8.
- **The notification-center delegate methods' bodies** (R10-F1 residual, wording per R11-F6) —
  `sad.md` §11 / spec §8.

## Verified clean / genuinely fixed (do not re-litigate in round 16)

- **20 full-bundle mutants executed**: 18 RED, 2 GREEN (NM-armUncond equivalent; NM-clearAfterPermission
  → R15-T1), 0 compile errors; plus 4 suite-scoped probe runs (PROBE-viaObserve ×3 variants,
  NM-armAfterAddReread repeat). Round-12/13/14 RED mutants re-run and still RED: NM8-hoist, NM8-drop,
  F5-noFanOutGate, F5-noGenGate, TAP-idGate, VAL-fanOnlyOnLanded, NM-armNoGen, CV-firstChar,
  NM-clearNoGen, F5-lateCapture; R14-T2's target NM-armAfterAdd RED.
- **The new test's concurrency**: `AddHoldingNotificationCentering` is `@MainActor`; `releaseHeldAdd()`
  guards an empty list and resumes via `removeFirst()`, so no continuation resumes twice; both waits are
  bounded `eventually`s (2 s, 5 ms poll); `heldAddCount == 1` genuinely distinguishes "suspended in
  `add`" from "not started" (FAKE-noHold fails there).
- **Docs in the fix pass, other than R15-S1**: the `wireNotificationAndSound` inline comment and doc,
  the `SessionFlowIntegrationTests` header, `sad.md` Flow 2, the arm-site comment — all match the
  TF-unwire / NM-armAfterAdd runs; every test name cited at HEAD exists; no other file under `App/`,
  `docs/features/session-flow/`, `docs/user-guide`, `docs/troubleshooting` or `README` quotes the old
  wording or a stale test count.
- **Boundaries, contracts, privacy**: nothing under `Packages/` or `project.yml` changed;
  `FocusCore/Sources` imports `Foundation` only; `FocusBar.xcodeproj` not in git; no new logging,
  network, `UserDefaults` or store path.

## Resolution

All findings resolved via `AskUserQuestion` (Andrii R, 2026-09-26), one grouped call of three
questions: **R15-T1 "Fix now"**; **R15-S1 "Fix now"** (headline + category assertion); **R15-O2 and
R15-O1 both folded in**. **None deferred, none dismissed.**

## Gate

**CHANGES REQUESTED** — every finding is stage 2, and they return to `implement`. Order (the doc batch
must be last):

1. **R15-T1** — the held-permission fake and test, RED under NM-clearAfterPermission; the ordering
   stated at the clear site in `run`.
2. **R15-O1 + R15-O2 + R15-S1(a)** — rework `transitionDuringTheAddLeavesNoStaleToken`: drive through
   `observe(… .timer)`, `#require` the token armed before the transition, `#expect` the posted category
   `session-flow.awaitingBreak`. Must stay RED under NM-armAfterAdd; the `permissionRequestCount` proxy
   may be replaced if batch 1 gives a direct signal.
3. **R15-S1(b)** — the artifact sweep, **after** batches 1–2: the R5-F12 headline in
   `handleLiveCompletion`; the arm-site comment and the test's own doc if batch 2 changed what they
   describe; `sad.md` Flow 2's R14-T2 sentence. Re-read every comment in each touched symbol (`run`,
   `observe`, `handleLiveCompletion`, the suite doc) and grep every file quoting each claim (`App/`,
   `tasks/`, `tasks.json`, `sad.md`, `spec.md`, test docs, `docs/user-guide`, `docs/troubleshooting`).
   Every "without it" / "fails under" sentence is backed by a run, never by reading.

Re-review the changed surface afterward — **round 16**, filed as `review-<date>-round16.md`.

The positive signal, with its evidence: **no stage-1 finding for the third round running, the artifact
chain intact for a fifteenth, and the stage-2 quality pass clean on its own.** The gate is stable for
an eleventh (6/6 app clean runs; three sensitive tests 0 % flaky over 20 runs). Every round-14 fix is
backed by an executed run: TF-unwire matches every doc sentence about it clause by clause, and
NM-armAfterAdd is RED at exactly the new test.

The pattern, stated precisely. **R15-T1 is the "which suspension" class at the last `await` in the
notifier's observation path** — round 13 covered the authorization check, round 14 `center.add`, and
round 15 the permission request. Once R15-T1 lands, each of those three `await`s has a test that is
RED when the state read or write around it is moved across it — round 16 should confirm that by run,
not by this sentence. **R15-S1 is the doc class in its quietest form yet: not a new false sentence, but
an old true one that a new paragraph in the same symbol made false** — the case CLAUDE.md's
"re-read every comment inside the symbol it touches" exists for. Round 15's addition to the rule: when
a fix documents a new exception, grep its own symbol for the absolute it is an exception to.
