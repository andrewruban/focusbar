# Review — session-flow — round 16 — 2026-09-26

**Verdict: CHANGES REQUESTED** (stage 2 only — **no stage-1 / AC finding**, fourth round running)

| | |
|---|---|
| Scope | `git diff e9f07ab7..HEAD` on `sdd/session-flow` at `39a7b17` — round 16, re-reviewing the whole feature diff after the round-15 fix pass (`affd3ef..39a7b17`, three commits: `65ff248`, `9b62328`, `39a7b17`, each read individually) |
| Diff stat (whole feature) | 110 files, 14,438 insertions / 357 deletions (94 commits); round-15 fix pass 4 files, +294 / −21 (incl. the round-15 record) |
| Reviewers | three clean-context `sdd:reviewer` passes (opus, parallel, independent): (1) stage-1 §4 US + §5 AC trace, per-finding verdicts on round 15, and the gate; (2) stage-2 quality/concurrency/boundaries/doc honesty (read-only, nothing executed); (3) test adequacy — **18 full-bundle mutants + 6 suite-scoped runs executed** in an isolated worktree, 4 clean full-bundle runs, 12 single-test flake runs |
| Baseline read | `spec.md` §4/§5/§6/§8, `sad.md` (+ `target_surfaces: [desktop-app]`, Flow 1/Flow 2, §11), all Accepted `adr/`, `data-model.md`, `contracts/`, `tasks.json`, `tasks/`, `tracker.md`, `CONTEXT.md`, `CLAUDE.md`, `docs/features/timer-core/contracts/public-api.md`, the round-15 record |
| Gate | `make vet` → exit 0 (3 s); `make test` → exit 0 (38 s wall; app `xcodebuild` testing phase 31.1 s; main tree, stage-1 run). **FocusCore 89 / 16 · FocusData 63 / 12 · app bundle 507 / 75** — all green (599 runs incl. 28 parameterized tests / 120 cases; from the xcresult bundle). 507 = 506 + 1 (`65ff248`: `tokenIsClearedWhileThePermissionRequestIsHeld`) + 0 (`9b62328`, a rework) + 0 (`39a7b17`) |
| Gate stability | **Clean-tree runs: app bundle 5/5 green** (stage-1 1/1; test-adequacy 4/4 in the worktree — 48.3 s cold incl. build, then 35.8 / 32.3 / 32.4 s; 507/507 each). **Flake rates, each test alone, one process per run: `tokenIsClearedWhileThePermissionRequestIsHeld` 6/6, `transitionDuringTheAddLeavesNoStaleToken` 6/6** — 12/12, 0 %; every xcresult checked to contain exactly one test case |
| NFR §6 | Not re-measured (no measured path changed); round-7 values stand. Notification delivery still honestly **unmeasured** |
| Isolation proof | Worktree `wt16` detached at `39a7b17` in the session scratchpad; every `xcodegen`/`xcodebuild` call through a script that `cd`s into it and aborts unless `pwd -P` and `git rev-parse --show-toplevel` equal the worktree, with its own `-derivedDataPath` and `-clonedSourcePackagesDirPath`, under `caffeinate -i timeout -s KILL 600`. Every mutant an asserted single-match replacement, restored with `git checkout -- .` and an asserted empty porcelain. The 9 `default.store*` files under `~/Library` (incl. the `com.focusbar.app` container store) and the `defaults export` md5s for `com.focusbar.app` / `com.focusbar.app.tests` byte-identical before and after. Worktree removed; main tree porcelain empty at `39a7b17`; the locked worktree at `c73f320` untouched |

## Trace summary

**No user story and no acceptance criterion has dropped out of the artifact chain — the sixteenth
consecutive intact round.** All 7 §4 user stories have ≥1 AC and ≥1 `sad.md` §6 flow (US-04 through
Flow 1's parallel sound step); all 16 §5 ACs (AC-01…AC-15 incl. AC-07b) appear in `tasks.json`, reach
production code and ≥1 test, and all 16 tasks are `done` in `tracker.md`. UI ACs reach ui tasks with
view/hosted tests (T9 AC-01–04, T10 AC-12/13, T11 AC-05, T12 AC-10/11). No AC is marked
`added-by-fix`. The round-15 fix pass changed comments in `NotificationManager.swift`, one test file,
`sad.md` and the round-15 record only — no production behaviour, spec, task, ADR, contract,
data-model, `Packages/` or `project.yml` file. `FocusCore/Sources` imports `Foundation` only; no store
write was added; no line-number citation was added.

## Round-15 per-finding verdicts

| # | Verdict | Evidence |
|---|---|---|
| R15-T1 | **CLOSED** | `PermissionHoldingNotificationCentering` + `tokenIsClearedWhileThePermissionRequestIsHeld`. **Executed:** NM-clearAfterPermission → RED 506/507, only the new test ("the superseded token must already be cleared while the permission request is in flight"). Defeat attempts: FAKE-noHoldPermission RED at the held `#require` (2.01 s, bounded), also combined with NM-clearAfterPermission — never a false green. The clear-site comment in `run(_:generation:)` states the ordering and cites the test |
| R15-O1 | **CLOSED** (its motive disclosed as unmet) | `transitionDuringTheAddLeavesNoStaleToken` drives `observe(.awaitingNext(next: .shortBreak), nil, .timer)` with a real generation. **Executed:** NM-armAfterAdd RED. NM-armAfterAddReread is **also RED** (at the R15-O2 require) — O1's original motive, tolerating that refactor, is given up for O2's literal pin; the test doc, the arm-site comment and `9b62328`'s message all say so. A gate decision, not a defect |
| R15-O2 | **CLOSED** | The token is `#require`d armed while the add is held. **Executed:** NM-dropArm RED 489/507, the new test at that require. The `permissionRequestCount` proxy is gone, replaced by the token going nil after it was required armed; the property is deleted and quoted nowhere outside `_review/` |
| R15-S1(a) | **CLOSED** | `#expect` on `session-flow.awaitingBreak`. **Executed:** CAT-breakAsFocus RED 504/507, incl. this test ("got 'session-flow.awaitingFocus'") |
| R15-S1(b) | **CLOSED-WITH-NEW-DEFECT → R16-S1, R16-S2** | The R5-F12 headline in `handleLiveCompletion`, the arm-site comment and the doc of `supersededGenerationDeliversInformationalOnly` are scoped. But the `@Test` title of that same test still states the absolute (R16-S1), and `sad.md` Flow 2 attributes a tap no-op to a test that never taps (R16-S2) |
| Batch order | **CLOSED** | `65ff248` (test + clear-site comment) → `9b62328` (test rework) → `39a7b17` (docs sweep; its only code change deletes the now-unused `permissionRequestCount`) |

**5 closed, 1 closed-with-new-defect (R15-S1(b)).**

## Findings and resolutions

All findings (three reviewer reports, merged) were resolved with the user (Andrii R) via
`AskUserQuestion`, 2026-09-26, in one grouped call of three questions. **All three resolved "Fix now";
none deferred, none dismissed.** Citations by symbol. Reviewer cross-references: S = stage-1,
Q = stage-2, T = test adequacy.

### R16-T1 — The one-shot flag next to the permission `await` is not pinned

(T; stage-2, low; pre-existing.) AC-10. `requestPermissionIfNeeded()` sets `hasRequestedPermission`
before `await center.requestAuthorization(options:)`. **Executed:** AW3-flagAfterAwait (move the flag
write below that `await`) → full bundle GREEN 507/507. `requestPermissionIfNeededIsOneShot` calls
sequentially against a fake that never suspends, so it cannot see the ordering. **Executed (probe):**
PROBE-oneShotHeld (first manual focus start held in its permission request, then `.idle` and a second
manual start, `#expect(heldPermissionRequestCount == 1)`) → GREEN on HEAD, RED under
AW3-flagAfterAwait ("requestAuthorization called 2 times while the first was in flight"). Two docs
assert the ordering with nothing behind them: `ObservationPlan.requestsPermission` ("is itself a
one-shot no matter how many focuses this is set for") and the comment in
`NotificationManagerTests.observeDoesNotRequestPermissionOnChainedFocusStart` ("set before its first
`await`"). Reasoned, not run against the real app: the production window lasts as long as the system
prompt stays unanswered; whether macOS would show a second dialog is unverified. This refutes round
15's prediction in part — of the three `await`s on the observation path, the authorization check and
`center.add` have every read/write pinned, and the permission request has its clear pinned but not
this flag.

**Fix now:** a test on `PermissionHoldingNotificationCentering`: hold the first manual focus start's
request (bounded `eventually` + `#require`), observe `.idle` then a second `.focus`/`.command`, use a
positive barrier (a `.timer` completion's `add` — main-actor Tasks from the same context run FIFO, as
the suite already relies on) rather than a negative wait, then `#expect(heldPermissionRequestCount == 1)`
and release every held request. It must be RED under AW3-flagAfterAwait. State the ordering at the
flag and cite the test; re-read the two docs above against it.

### R16-S2 — `sad.md` credits the tap no-op to a test that never taps

(S and Q, filed independently; stage-2, low, doc honesty.) AC-09. `sad.md` Flow 2: "with its token
cleared, their tap is a no-op (review round 15, R15-S1, asserted by the same test)".
`transitionDuringTheAddLeavesNoStaleToken` asserts the posted category and the nil token only; it
never calls `handleTappedAction` and has no controller to observe. The code comment in
`handleLiveCompletion` states it correctly ("asserts both the posted category and the token"); the
overclaim entered in the sweep batch `39a7b17`. A regression in the tap path for this window would
not turn the test red.

**Fix now (make it true):** give the test a controller; after the release, call
`handleTappedAction(notificationID: request.identifier, actionIdentifier: NotificationManager.startNextActionIdentifier)`
and `#expect` the controller's state unchanged. It must be RED under a mutant that lets that tap
through (e.g. TAP-idGate). Then the `sad.md` sentence and the test doc's "is what makes a tap on them a
no-op" describe an assertion that exists.

### R16-S1 — The `@Test` title keeps the absolute R15-S1 scoped everywhere else

(S; Q observed the same reasoning paragraph; stage-2, low, doc honesty — the recurring class.)
AC-07, AC-09. `supersededGenerationDeliversInformationalOnly`'s title reads "a completion whose
generation has been superseded delivers an INFORMATIONAL notification, never buttons guaranteed to
no-op" — five lines below its own doc's new parenthetical naming the exception. The round-15 sweep
grepped "INFORMATIONAL copy" / "dead button"; the title says "INFORMATIONAL notification" / "buttons
guaranteed to no-op". The failure message inside the same test is fine — it fires only in that test's
already-superseded case.

**Fix now, with the nits folded in (last batch):**
- scope the title to a completion already superseded when its delivery reads `isCurrent`;
- the clear-site comment in `run(_:generation:)`: "an XPC call at a manual focus start" → the FIRST
  manual focus start (`requestPermissionIfNeeded` returns without suspending after that);
- the suite's `.timeLimit` doc: rewrap the over-long line and have "how many checks or posts" also
  cover held permission requests;
- `transitionDuringTheAddLeavesNoStaleToken`: the `posted` wait result is only interpolated — assert
  it or drop it;
- optionally, the R5-F12 reasoning paragraph in `handleLiveCompletion` ("only armed when current, so …
  guaranteed to be rejected") — the in-flight residual is rejected by the later clear, not by
  arm-gating; one clause.

### Observed, not filed

- **Equivalent mutants (executed GREEN, argued):** AW3-newestAfterPermission — a `.command` plan arms
  nothing, its clear has already run, so the id guard rejects every tap the generation gate would;
  TAP-noConsume — the tapped command's transition bumps `owedWriteGeneration` synchronously, so
  `hasTransitionAwaitingFanOut` and then the generation gate reject a repeat until the clear lands;
  non-equivalent only for a notifier without `transitionFanOut`, which `wireNotificationAndSound`
  never builds. (T.)
- **FAKE-countNoHold false green:** a fake that counts permission requests without holding them passes
  under NM-clearAfterPermission. The fake as written derives the count from stored continuations, so
  it is sound; the same coupling protects `AddHoldingNotificationCentering`. (T.)
- **Single-catcher mutants:** NM-clearAfterPermission, NM-armAfterAdd, NM8-hoist, AW1-hoistGen,
  F5-noGenGate, TAP-idGate, VAL-fanOnlyOnLanded are each caught by exactly one test. (T.)
- **Same leak as round 15:** an early failure in `transitionDuringTheAddLeavesNoStaleToken` strands the
  `observe` Task in the held `add` — a leak, never a hang or a false green. (Q.)
- `PermissionHoldingNotificationCentering.addedRequests` is never read. (Q.)
- Task-file frontmatters still `status: "todo"` vs `tracker.md` all `done` — unchanged since round 13.

### Deferred (carried forward in `spec.md` §8, owner Andrii R)

- **[R2-F16]** `NotePromptModel.refresh()`'s per-session actor round-trip — unchanged.
- **Focus-picker start-button binding** (R9-F9 residual) — `sad.md` §11 / spec §8.
- **The notification-center delegate methods' bodies** (R10-F1 residual, wording per R11-F6) —
  `sad.md` §11 / spec §8.

## Verified clean / genuinely fixed (do not re-litigate in round 17)

- **18 full-bundle mutants executed**: 15 RED, 3 GREEN (2 equivalent; AW3-flagAfterAwait → R16-T1),
  0 compile errors; plus 6 suite-scoped runs. New REDs: AW1-hoistBoth, AW1-hoistGen (authorization
  `await`), CLR-skipOnPermission, PLAN-permAnyFocus, REQ-noOneShot, CAT-breakAsFocus. Prior REDs re-run
  and still RED: NM8-hoist, F5-noGenGate, TAP-idGate, VAL-fanOnlyOnLanded, TF-unwire (same three tests
  as round 15), NM-armAfterAdd, NM-clearAfterPermission, NM-dropArm.
- **Concurrency (reasoned, Q):** every `await` on the observation path — in `run`, the generation max
  and the clear precede the permission `await`, and no plan has both a permission request and a
  delivery (`requestsPermission` needs `.command`, `deliverable` needs `.timer`), so nothing is read
  after it; in `handleLiveCompletion`, `isCurrent` is read after the authorization `await` and the arm
  precedes `center.add` with no suspension between; `handleTappedAction` is synchronous and its main-
  actor hop checks all three guards when it runs.
- **The new fake**: `@MainActor`; `releaseHeldPermissionRequest()` guards an empty list and resumes via
  `removeFirst()`; both waits bounded; `heldPermissionRequestCount == 1` can only come from the
  `.command` focus start; the `#expect` precedes the release, so a red run still resumes.
- **Docs in the fix pass, other than R16-S1/S2**: the R5-F12 headline, the arm-site comment ("fails …
  at that require, whether or not `isCurrent` is re-read" — matches the NM-armAfterAddReread run), the
  clear-site comment (modulo the "first" nit), `sad.md` Flow 2's R15-T1 sentence. Every test name
  cited at HEAD exists; no stale test count in `docs/features/session-flow` or `README.md`.
- **Boundaries, contracts, privacy**: nothing under `Packages/` or `project.yml` changed;
  `FocusBar.xcodeproj` not in git; no new logging, network, `UserDefaults` or store path.

## Resolution

All findings resolved via `AskUserQuestion` (Andrii R, 2026-09-26), one grouped call of three
questions: **R16-T1 "Fix now"**; **R16-S2 "Fix now — make it true"** (the test taps); **R16-S1 "Fix
now, with nits"**. **None deferred, none dismissed.**

## Gate

**CHANGES REQUESTED** — every finding is stage 2, and they return to `implement`. Order (the doc batch
must be last):

1. **R16-T1** — the held-first-request test, RED under AW3-flagAfterAwait; the ordering stated at the
   flag in `requestPermissionIfNeeded`, citing the test.
2. **R16-S2** — `transitionDuringTheAddLeavesNoStaleToken` taps the posted notification's action and
   asserts the controller unchanged; RED under a mutant that lets the tap through. Assert or drop the
   `posted` wait in the same edit.
3. **R16-S1 + nits + R16-S2's doc side** — the artifact sweep, **after** batches 1–2: the `@Test`
   title of `supersededGenerationDeliversInformationalOnly`; the clear-site comment in `run`; the
   suite `.timeLimit` doc; `ObservationPlan.requestsPermission` and the
   `observeDoesNotRequestPermissionOnChainedFocusStart` comment now backed by the batch-1 test;
   `sad.md` Flow 2's R15-S1 sentence and the test's own doc against what batch 2 asserts. Re-read every
   comment in each touched symbol (`requestPermissionIfNeeded`, `run`, `observe`,
   `handleLiveCompletion`, `ObservationPlan`, the suite doc) and grep every file quoting each claim —
   **by meaning, not only by the phrase last used**: grep "never buttons", "guaranteed to no-op",
   "informational", "one-shot", "before its first `await`" across `App/`, `tasks/`, `tasks.json`,
   `sad.md`, `spec.md`, test docs, `docs/user-guide`, `docs/troubleshooting`. Every "without it" /
   "fails under" sentence is backed by a run, never by reading.

Re-review the changed surface afterward — **round 17**, filed as `review-<date>-round17.md`.

The positive signal, with its evidence: **no stage-1 finding for the fourth round running, the
artifact chain intact for a sixteenth.** The gate is stable for a twelfth (5/5 clean app runs; the two
new or reworked tests 0 % flaky over 12 runs). Every round-15 fix is backed by an executed run:
NM-clearAfterPermission, NM-armAfterAdd, NM-dropArm and CAT-breakAsFocus are each RED at exactly the
assertion the fix added.

The pattern, stated precisely. **R16-T1 is the "which suspension" class one write further along the
same `await`**: round 15 pinned the read-side clear before the permission request, but the flag
written just before that same `await` — in the callee, not in `run` — was not moved by anyone until
this round. Round 16's addition: when pinning an ordering around an `await`, pin *every* read and write
adjacent to it, including those inside the awaited callee. **R16-S1 and R16-S2 are the doc class
twice more**: an absolute surviving in a `@Test` title the sweep's grep phrase did not match, and a
sweep sentence that credited a test with an assertion it does not make. Round 16's addition to the
rule: grep a claim by what it means, not by the words the last fix used; and "asserted by X" is
itself a claim to back by reading X's `#expect`s.
