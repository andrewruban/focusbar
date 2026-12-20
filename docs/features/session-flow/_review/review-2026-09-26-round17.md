# Review — session-flow — round 17 — 2026-09-26

**Verdict: CHANGES REQUESTED** (stage 2 only — **no stage-1 / AC finding**, fifth round running)

| | |
|---|---|
| Scope | `git diff a5f56084..HEAD` on `sdd/session-flow` at `859b598` — round 17, re-reviewing the whole feature diff after the round-16 fix pass (`0ebf312..859b598`, three commits: `84a96f4`, `b41b40d`, `859b598`, each read individually) |
| Reviewers | three clean-context `sdd:reviewer` passes (opus, parallel, independent) — the round-16 fixes were written in the orchestrating session, so the verdict rests on these: (1) stage-1 §4 US + §5 AC trace, per-finding verdicts on round 16, and the gate; (2) stage-2 quality/concurrency/boundaries/doc honesty (read-only, nothing executed); (3) test adequacy — **27 mutated full-bundle runs** (20 production mutants, one run twice, + 6 test-side changes) in an isolated worktree, 4 clean full-bundle runs, 12 single-test flake runs |
| Baseline read | `spec.md` §4/§5/§6/§8, `sad.md` (+ `target_surfaces: [desktop-app]`, the §6 flows and coverage table, §11), all Accepted `adr/`, `data-model.md`, `contracts/`, `tasks.json`, `tasks/`, `tracker.md`, `CONTEXT.md`, `CLAUDE.md`, the round-16 record |
| Gate | `make vet` → exit 0 (2 s); `make test` → exit 0 (37 s wall; app testing phase 29.2 s; main tree, stage-1 run). **FocusCore 89 / 16 · FocusData 63 / 12 · app bundle 508 / 75** — all green (600 runs incl. 28 parameterized tests / 120 cases; from the xcresult). 508 = 507 + 1 (`84a96f4`: `secondManualStartDuringAHeldPermissionRequestDoesNotRequestAgain`) + 0 (`b41b40d`, a rework) + 0 (`859b598`, a title rename) |
| Gate stability | **Clean-tree runs: app bundle 5/5 green** (stage-1 1/1; test-adequacy 4/4 in the worktree — 50.1 s cold incl. build, then 34.6 / 32.9 / 32.9 s; 508/508 each). **Flake rates, each test alone, one process per run: `secondManualStartDuringAHeldPermissionRequestDoesNotRequestAgain` 6/6, `transitionDuringTheAddLeavesNoStaleToken` 6/6** — 12/12, 0 %; every xcresult checked to contain exactly one, correctly named, test case |
| NFR §6 | Not re-measured (no measured path changed); round-7 values stand. Notification delivery still honestly **unmeasured** |
| Isolation proof | Worktree `wt17` detached at `859b598` in the session scratchpad; every `xcodegen`/`xcodebuild` call through a script that `cd`s into it and aborts unless `pwd -P` and `git rev-parse --show-toplevel` equal the worktree, with its own `-derivedDataPath` and `-clonedSourcePackagesDirPath`, under `caffeinate` + `timeout -s KILL 600`. Every mutant an asserted single-match replacement, restored with `git checkout -- .` and an asserted empty porcelain. The 9 `default.store*` files under `~/Library` and the `defaults export` md5s for `com.focusbar.app` / `com.focusbar.app.tests` byte-identical before and after. Worktree removed; main tree porcelain empty at `859b598`; the locked worktree at `270d284` untouched. **Host caveat:** idle/DarkWake sleep inflated three runs' wall time (267.8 s, 231.0 s, 1089.2 s) — `caffeinate -i` does not hold through DarkWake; switched to `caffeinate -dims`, after which every run took 33–40 s. Sleep can only cause false REDs; every RED failed at its expected assertion, and the one inflated GREEN (REQ-reaskOnDecline) was re-run at 34.6 s, GREEN again |

## Trace summary

**No user story and no acceptance criterion has dropped out of the artifact chain — the seventeenth
consecutive intact round.** All 7 §4 user stories have ≥1 AC (US-01: AC-01/02/14/15; US-02: AC-03/04;
US-03: AC-07/07b/08/09; US-04: AC-11; US-05: AC-12/13/14/15; US-06: AC-05/06; US-07: AC-10) and ≥1
`sad.md` §6 flow per the §6 coverage table (US-04 through Flow 1's parallel sound step; AC-06 a
static App Sandbox property). All 16 §5 ACs appear in `tasks.json`, reach production code and ≥1
test, and all 16 tasks are `done` in `tracker.md`. UI ACs reach ui tasks with view/hosted tests (T9
AC-01–04, T10 AC-12/13, T11 AC-05, T12 AC-10/11). No AC is marked `added-by-fix`. The round-16 fix
pass changed comments in `NotificationManager.swift`, two test files, `sad.md` and the round-16 record
only. `FocusCore/Sources` imports `Foundation` only; no store write, logger, network or `UserDefaults`
path was added; no line-number citation was added.

## Round-16 per-finding verdicts

| # | Verdict | Evidence |
|---|---|---|
| R16-T1 | **CLOSED** | `secondManualStartDuringAHeldPermissionRequestDoesNotRequestAgain`. **Executed:** AW3-flagAfterAwait → RED 507/508, only the new test, at its behavioural `#expect` ("(fake.heldPermissionRequestCount → 2) == 1 … requested 2 times"); AW3-deferFlag (`defer { hasRequestedPermission = true }`) RED the same way; FAKE-noHoldPermission RED at the held `#require` in bounded time (2.004 s / 2.010 s). The ordering is stated at the flag, citing the test. Its barrier doc is R17-Q1 |
| R16-S2 | **CLOSED** | `transitionDuringTheAddLeavesNoStaleToken` parks a controller in `.awaitingNext(next: .shortBreak)` and taps the posted request's own id. **Executed:** TAP-idGate → RED at the new tap `#expect` (got `.breakRunning`), also in `secondLiveCompletionInvalidatesThePrevious` — no longer a single-catcher mutant; TAP-nilAccepts (new) RED, caught only by this test; NM-armAfterAdd still RED at the arm `#require`. The doc side (`sad.md` Flow 2, the R5-F12 paragraph, the test doc) names exactly the three assertions |
| R16-S1 | **CLOSED** | The `@Test` title of `supersededGenerationDeliversInformationalOnly` is scoped to a completion already superseded when its delivery reads `isCurrent`. Re-grepped by meaning by two reviewers; the remaining hits (`observe`'s doc, the user guide's "by the time the notification is ready to send", `sad.md`'s R6-F12 note) are scoped |
| Nits | **CLOSED** | Clear-site comment in `run(_:generation:)` says the FIRST manual focus start; suite `.timeLimit` doc rewrapped and covers permission requests; the `posted` wait is `#require`d; the R5-F12 reasoning clause is scoped |
| R16-T1 doc side | **CLOSED** | `ObservationPlan.requestsPermission`, `hasRequestedPermission`'s doc and the `observeDoesNotRequestPermissionOnChainedFocusStart` comment cite the batch-1 test; the ordering claims hold against it |
| Batch order | **CLOSED** | `84a96f4` (test + flag comment) → `b41b40d` (test only) → `859b598` (comments, one title, `sad.md`); no symbol the sweep touched was changed afterwards |

**All round-16 findings closed; none with a new defect in the code.** R17-Q1 is a defect in a doc the
round-16 batch-1 commit wrote.

## Findings and resolutions

Both findings were resolved with the user (Andrii R) via `AskUserQuestion`, 2026-09-26, one grouped
call of two questions. **Both "Fix now"; none deferred, none dismissed.** Citations by symbol.
Reviewer cross-references: S = stage-1, Q = stage-2, T = test adequacy.

### R17-T1 — The "declines it" half of AC-10 is never exercised

(T; stage-2, low; pre-existing.) AC-10. AC-10's Given is literally "asked for notification permission
at their first focus start and declines it"; `hasRequestedPermission`'s doc says the app never asks
again "however many times a later focus starts and finds it still declined". But
`FakeUserNotificationCentering.stubbedRequestAuthorizationResult` is never set to `false` anywhere in
`App/FocusBarTests`, and no fake's `requestAuthorization` throws — every one-shot test runs against a
center that grants. `deniedPermissionNeverBlocksSoundOrNoteEligibility` stubs only the authorization
*status*; its request still returns `true`, and it starts once. **Executed:** REQ-reaskOnDecline
(`if (try? await center.requestAuthorization(options: [.alert])) != true { hasRequestedPermission = false }`)
→ GREEN 508/508, twice; REQ-reaskOnThrow (`do { _ = try await … } catch { hasRequestedPermission = false }`)
→ GREEN 508/508. Not equivalent at the contract the suite already measures (the number of
`requestAuthorization` calls): each adds one request per later manual focus start. Whether macOS would
re-show its prompt after a recorded denial is unverified — reasoned, not run against the real app. The
production code is correct today; only the test is missing.

**Fix now:** parameterise `requestPermissionIfNeededIsOneShot` over a granted, a declined
(`stubbedRequestAuthorizationResult = false`) and a throwing (a new stubbed error on
`FakeUserNotificationCentering`) request. It must be RED under REQ-reaskOnDecline and
REQ-reaskOnThrow, and GREEN on HEAD. Then `hasRequestedPermission`'s "finds it still declined" is
backed.

### R17-Q1 — The new test's barrier doc credits task start order for work its wait does

(Q, filed; S observed and did not file; T's runs supply the mechanism; stage-2, low, doc honesty — a
defect in a doc `84a96f4` wrote.) AC-10. The doc of
`secondManualStartDuringAHeldPermissionRequestDoesNotRequestAgain` says, unqualified, "main-actor
`Task`s spawned from one context start in order, so by the time its post lands the second start has
already …". `NotificationManager.newestStartedObservationGeneration`'s doc says the opposite ("Swift
does not promise those `Task`s start in creation order"), and every other FIFO barrier in the bundle
labels the order a PREMISE (`observeIgnoresCommandOrigin`, `observeDoesNotRequestPermissionOnChainedFocusStart`,
R7-F8). **Executed, which settles what is load-bearing:**
- BAR-dropAll + AW3-flagAfterAwait (barrier observe, wait and `#require` removed) → **GREEN, a false
  green** — the wait is required;
- BAR-reorder + AW3-flagAfterAwait (barrier observed *before* `.idle` and the second start) → still
  RED; BAR-reorder on HEAD GREEN;
- BAR-yieldOnly + AW3-flagAfterAwait (barrier replaced by one `await Task.yield()`) → still RED;
- BAR-dropObserveOnly (HEAD) → RED at the barrier `#require` in 2.008 s.

So the catch does not rest on start order: `eventually` checks once (fails), then its sleep lets every
queued main-actor Task run, in any order. What it *does* rest on, and the doc does not say, is that
the second start's path to `heldPermissionRequests.append` never leaves the main actor —
`PermissionHoldingNotificationCentering` is `@MainActor`, so its continuation is stored before the
Task first suspends. Made `nonisolated` or an `actor` (R8-F7's shape of change), the append could hop
off, the barrier's post land first, and the `#expect` read 1 under AW3-flagAfterAwait — a false green.

**Fix now (rewrite to what the runs show):** say the barrier's *wait* is what the catch rests on — the
suspension lets every queued main-actor Task run, so start order is not relied on (BAR-reorder and
BAR-yieldOnly still RED; BAR-dropAll a false green); state the PREMISE that is load-bearing — the fake
stays `@MainActor`, so the second request is stored before its Task first suspends; and put one
sentence on the fake's own doc saying the same, since that is where the change would be made. The
fake's doc should also name its R16-T1 use (the counter), not only R15-T1's.

### Observed, not filed

- **Equivalent mutants (executed GREEN, argued):** AW3-newestAfterPermission — delaying the max only
  moves *when* a tap is rejected, never *whether* (the clear has already run, so the id guard rejects
  what the generation gate would); PERM-detached (`Task { await self.requestPermissionIfNeeded() }`) —
  no plan both requests and delivers, so nothing follows the `await`; combined with
  AW3-flagAfterAwait it is RED, so the new test still catches the flag regression. (T.)
- **Single-catcher mutants at HEAD:** NM-clearAfterPermission, NM-armAfterAdd, F5-noGenGate,
  F5-noFanOutGate, VAL-fanOnlyOnLanded, NM8-hoist-fanOnly, AW1-hoistGen, TAP-nilAccepts,
  AW3-flagAfterAwait. (T.)
- **The new test does not require that the second start's plan requests permission** — a combined
  regression (plan stops requesting *and* flag moved) would pass it, but
  `observationPlanNeverDeliversForACommand` pins the plan alone (PLAN-permAnyCommand RED). (Q.)
- **Platform behaviour stated as fact** ("the request stays open while the system prompt is
  unanswered") in the flag comment and the test doc — consistent with Apple's documented
  `requestAuthorization`, never run against the real app; the round-16 record already labels it
  reasoned. (Q.)
- **Same leak as rounds 15–16**: an early `#require` failure in `transitionDuringTheAddLeavesNoStaleToken`
  strands its held `add` — a leak, never a hang or a false green. (Q.)
- Task-file frontmatters still `status: "todo"` vs `tracker.md` all `done` — unchanged since round 13.

### Deferred (carried forward in `spec.md` §8, owner Andrii R)

- **[R2-F16]** `NotePromptModel.refresh()`'s per-session actor round-trip — unchanged.
- **Focus-picker start-button binding** (R9-F9 residual) — `sad.md` §11 / spec §8.
- **The notification-center delegate methods' bodies** (R10-F1 residual, wording per R11-F6) —
  `sad.md` §11 / spec §8.

## Verified clean / genuinely fixed (do not re-litigate in round 18)

- **Mutants executed at HEAD, RED**: AW3-flagAfterAwait, AW3-deferFlag, TAP-idGate, TAP-nilAccepts,
  NM-armAfterAdd, NM-clearAfterPermission, NM8-hoist (both reads), NM8-hoist-fanOnly, AW1-hoistGen,
  F5-noGenGate, F5-noFanOutGate, VAL-fanOnlyOnLanded, TF-unwire (same three tests as rounds 14–16),
  CAT-breakAsFocus, PLAN-permAnyCommand, AW3 + PERM-detached. GREEN: AW3-newestAfterPermission and
  PERM-detached (equivalent, argued above); REQ-reaskOnDecline, REQ-reaskOnThrow (→ R17-T1). 0 compile
  errors.
- **Every existing statement adjacent to the three observation-path `await`s is pinned against being
  moved** — authorization check (both reads), `center.add` (the arm), permission request (the clear,
  the flag, in `run` and in the callee). What round 16 did not cover is a *new* write after the
  permission `await` — R17-T1.
- **The reworked add-window test's concurrency**: the tap discriminates (at the tap both generations
  are 2 and `transitionFanOut` is nil, so the id conjunct is the only guard left); the equality
  `#expect` cannot pass on a mis-parked controller; `sut.controller` is weak, held by the local, read
  only in `handleTappedAction`.
- **The new test's mechanics**: `#require(held)` genuinely separates held from not-yet-run; both waits
  bounded under the suite's 1-minute `.timeLimit`; the `defer` loop is synchronous, main-actor,
  terminating, and releases a regression's extra requests too.
- **Docs in the round-16 pass, other than R17-Q1**: every claim in `requestPermissionIfNeeded`,
  `hasRequestedPermission`, `ObservationPlan`, `run`, `handleLiveCompletion`, the suite doc, the three
  touched tests, the `NotificationManagerTests` comment and `sad.md` Flow 2 matches the code and a named
  test's `#expect`s; every test name cited exists at HEAD.
- **Boundaries, contracts, privacy**: nothing under `Packages/` or `project.yml` changed;
  `FocusBar.xcodeproj` not in git.

## Resolution

Both findings resolved via `AskUserQuestion` (Andrii R, 2026-09-26), one grouped call of two
questions: **R17-T1 "Fix now"** (parameterised one-shot test: granted / declined / throwing);
**R17-Q1 "Fix now — rewrite to what the runs show"**. **None deferred, none dismissed.**

## Gate

**CHANGES REQUESTED** — both findings are stage 2, and they return to `implement`. Order (the doc batch
must be last):

1. **R17-T1** — `FakeUserNotificationCentering` gains a stubbed request error;
   `requestPermissionIfNeededIsOneShot` runs over granted / declined / throwing; RED under
   REQ-reaskOnDecline and REQ-reaskOnThrow, GREEN on HEAD.
2. **R17-Q1 + R17-T1's doc side** — the sweep, **after** batch 1: the barrier doc of
   `secondManualStartDuringAHeldPermissionRequestDoesNotRequestAgain`; `PermissionHoldingNotificationCentering`'s
   doc (the `@MainActor` premise, and its R16-T1 use); `hasRequestedPermission`'s "finds it still
   declined" and `requestPermissionIfNeeded`'s AC-10 doc against the batch-1 test. Re-read every comment
   in each touched symbol and grep by meaning — "in order", "FIFO", "PREMISE", "declined", "never asks
   again", "one-shot", "start in" — across `App/`, `tasks/`, `tasks.json`, `sad.md`, `spec.md`, test
   docs, `docs/user-guide`, `docs/troubleshooting`. Every "false green without" / "RED under" sentence is
   backed by a run, never by reading.

Re-review the changed surface afterward — **round 18**, filed as `review-<date>-round18.md`.

The positive signal, with its evidence: **no stage-1 finding for the fifth round running, the artifact
chain intact for a seventeenth, and every round-16 fix closed with no new code defect.** The gate is
stable for a thirteenth (5/5 clean app runs; the new and reworked tests 0 % flaky over 12 runs). Round
16's claim — every read/write adjacent to the three `await`s pinned against being moved — is confirmed
by run for every existing statement.

The pattern, stated precisely. **R17-T1 is not the "which suspension" class but its complement: a
branch the fakes never take.** Every permission fake grants, so the AC's own Given ("declines it") was
never executed — the gap mutation finds when a fake has only one answer. Round 17's addition: for each
fake method a production branch depends on, check that some test drives every answer it can give
(grant / decline / throw). **R17-Q1 is the doc class in a new place: a test's explanation of *why it
works***, which the round-16 writer asserted from belief and the runs contradicted in part — the
premise it named is not what the catch rests on, and the one it rests on went unnamed. Round 17's
addition: a test's doc that says why its barrier catches a mutant is itself a claim, backed by
removing and moving the barrier under that mutant, not by reasoning.
