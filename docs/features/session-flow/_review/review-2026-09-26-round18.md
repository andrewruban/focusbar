# Review — session-flow — round 18 — 2026-09-26

**Verdict: CHANGES REQUESTED** — **one stage-1 finding (low)**, the first in five rounds, plus five
stage-2 findings (one medium).

| | |
|---|---|
| Scope | `git diff a5f56084..HEAD` on `sdd/session-flow` at `dcffd6a` — round 18, re-reviewing the whole feature diff after the round-17 fix pass (`859b598..dcffd6a`, two commits: `fe9bb06`, `dcffd6a`, each read individually) |
| Reviewers | three clean-context `sdd:reviewer` passes (opus, parallel, independent) — the round-17 fixes were written in the orchestrating session, so the verdict rests on these: (1) stage-1 §4 US + §5 AC trace (AC-10 clause by clause), per-finding verdicts on round 17, and the gate; (2) stage-2 quality/boundaries/doc honesty (read-only); (3) test adequacy — **25 mutated full-bundle runs** (24 compiled, 1 compile error) in an isolated worktree, applying round 17's rule to every `UserNotificationCentering` method; 4 clean full-bundle runs, 10 single-test flake runs |
| Gate | `make vet` → exit 0 (2 s); `make test` → exit 0 (35 s wall; app testing phase 28.5 s). **FocusCore 89 / 16 · FocusData 63 / 12 · app bundle 508 tests / 75 suites, 602 test cases** (29 parameterised tests / 123 cases). Delta from round 17: 0 tests, +2 cases (`requestPermissionIfNeededIsOneShot` parameterised: 1 → 3) |
| Gate stability | Clean HEAD runs: **5/5 green** (stage-1 1/1; test-adequacy 4/4 — 50.2 s cold, then 34.3 / 32.6 / 33.0 s; 508 / 602 each, 0 "Restarting" lines). Flake runs: `requestPermissionIfNeededIsOneShot` 5/5 (each xcresult exactly its 3 cases), `secondManualStartDuringAHeldPermissionRequestDoesNotRequestAgain` 5/5 — 0 %. **But see R18-G1: the gate itself can pass a crashed case** |
| NFR §6 | Not re-measured (no measured path changed); round-7 values stand. Notification delivery still honestly **unmeasured** |
| Isolation proof | Worktree `wt18` detached at `dcffd6a` in the session scratchpad; every `xcodegen`/`xcodebuild` call through a script that aborts unless `pwd -P` and `git rev-parse --show-toplevel` equal the worktree, own `-derivedDataPath` / `-clonedSourcePackagesDirPath`, under `caffeinate -dims` + `timeout -s KILL 600`. Each mutant an asserted single-match replacement, restored with `git checkout -- .` and an asserted empty porcelain. The 9 `default.store*` files and the `defaults export` md5s byte-identical before and after. Only `wt18` removed; the locked worktree at `270d284` untouched; main tree porcelain empty at `dcffd6a`. The REQ-tryBang and PROBE runs left six `FocusBar-2026-09-26-16*.ips` crash reports in `~/Library/Logs/DiagnosticReports` — expected, from deliberately crashing mutants |

## Trace summary

**No user story and no AC has dropped out of the artifact chain — the eighteenth consecutive intact
round** (all 7 §4 US → ≥1 AC and a §6 flow; all 16 §5 ACs → `tasks.json` → code → ≥1 test; T1–T16
`done`; UI ACs → view/hosted tests; no `added-by-fix`). **But one AC clause is not asserted** — R18-S1.

AC-10, clause by clause (reviewer 1):

| Clause | Asserting test | Status |
|---|---|---|
| Asked at the first focus start | `observeRequestsPermissionOnManualFocusStart` | covered |
| Not asked again — incl. after a decline / a throw | `requestPermissionIfNeededIsOneShot(answer:)`, `secondManualStartDuringAHeldPermissionRequestDoesNotRequestAgain`, `observeDoesNotRequestPermissionOnChainedFocusStart` | covered |
| No notification fires | `declinedAuthorizationDeliversNothing` | covered (`.denied` only — R18-T2) |
| Sound unaffected | `deniedPermissionNeverBlocksSoundOrNoteEligibility` (`playCount == 1`) | covered |
| Note prompt unaffected | same test, via "session recorded" only | **proxy** (R18-S1) |
| Focus intent unaffected | — | **not asserted** (R18-S1) |
| Settings section | `NotificationSoundSettingsMuteTests`, `SettingsViewTests.declinedPermissionGuidanceRenders`, `CompositionPersistenceTests` | covered |
| Later grant resumes / decline never cached | `laterGrantedAuthorizationResumesWithoutReset`, `authorizationCheckedFreshEveryAttempt` | covered |

## Round-17 per-finding verdicts

| # | Verdict | Evidence |
|---|---|---|
| R17-T1 | **CLOSED** | **Executed:** REQ-reaskOnDecline RED in `.declined` and `.throwing` ("the app asked 3 times"), REQ-reaskOnThrow RED in `.throwing` only; `.granted` passed under both — the granted case alone catches neither. GREEN on HEAD |
| R17-T1 doc side | **CLOSED** | `hasRequestedPermission` and `requestPermissionIfNeeded` cite the declined/throwing cases, which assert exactly that |
| R17-Q1 | **CLOSED** (sibling gap → R18-Q1, premise wording → R18-Q2) | **Executed at HEAD:** BAR-reorder + AW3 RED, BAR-yieldOnly + AW3 RED, BAR-dropAll + AW3 GREEN (false green, as the doc says), BAR-reorder on HEAD GREEN. "`eventually` checks once, then suspends" matches `EventuallyWait.swift` |
| Batch order | **CLOSED** | `fe9bb06` tests only → `dcffd6a` comments only |

## Findings and resolutions

All findings were resolved with the user (Andrii R) via `AskUserQuestion`, 2026-09-26, one grouped
call of four questions. **All "Fix now"; none deferred, none dismissed.** Citations by symbol.
S = stage-1 reviewer, Q = stage-2, T = test adequacy.

### R18-S1 — AC-10's "focus intent continue to work" is asserted by no test (stage-1, low)

(S; pre-existing.) AC-10: "sound, the note prompt, and focus intent continue to work exactly as if
permission had never been requested". `SessionFlowIntegrationTests.deniedPermissionNeverBlocksSoundOrNoteEligibility`
starts the focus with `title: "deep work"` but never asserts the recorded session's title; the note
prompt is backed only by `recordedSessions.count == 1`; and its fake stubs a `.denied` *status* while
its permission request still **grants** — R17-T1's pattern one layer up. It also waits with fixed
30 ms sleeps. A regression that dropped or rewrote the title on the denied path would pass the bundle.
Low risk — nothing in the notification path touches `title` today — but the clause is unbacked.

**Fix now:** in that test, make the request decline (`stubbedRequestAuthorizationResult = false`),
`#expect` the recorded session's title is `"deep work"`, and replace the fixed sleeps with bounded
`eventually` waits. RED under a mutant that drops the title on this path (e.g. in the coordinator's or
controller's record path); GREEN on HEAD.

### R18-G1 — The gate can report a crashed test case as passed (stage-2, MEDIUM)

(T; pre-existing; `Makefile` `test-app`, outside the feature's code but the gate CLAUDE.md names.)
**Executed:** REQ-tryBang (`try?` → `try!` on the permission request) — run 1 of 4: `xcodebuild` exit
0, xcresult `result=Passed`, 508/508 tests, but **601 cases** (the `.throwing` case missing); the
action log shows "Restarting after unexpected exit, crash, or test timeout" twice, and
`FocusBar-2026-09-26-162809.ips` shows `EXC_BREAKPOINT` in `requestPermissionIfNeeded()`. Runs 2–4 of
the same mutant: exit 65, "Crash: FocusBar at …requestPermissionIfNeededIsOneShot(answer:)". So one
run in four let a crash through as a pass. The per-test count cannot show it; only the case count or
the restart line does. The restart line appeared 0 times in 4 clean runs.

**Fix now:** `test-app` writes a `-resultBundlePath` and fails when the action log contains
"Restarting after unexpected exit" (or the xcresult reports a crash). Prove it: a crashing mutant must
fail `make test` every time, including a run where xcodebuild itself exits 0. Recorded here because
round 18 found it; it strengthens the gate for every later part.

### R18-T1 — No test makes `center.add` fail (stage-2, low)

(T.) AC-07, AC-10. `handleLiveCompletion` ends in `try? await center.add(request)`; none of the five
fakes ever fails `add`. **Executed:** ADD-tryBang (`try!`) → GREEN 508 / 602, 0 restarts — not
equivalent: a failed post would crash the app and the timer with it. ADD-disarmOnFail (clear the token
in `catch`) → GREEN; equivalent alone, but not if a newer completion armed its token while the older
`add` was in flight (the older failure would wipe the newer token — AC-07's live button dead).
Reasoned, not run against the real app: the real `add` can fail, e.g. permission revoked between the
status check and the post.

**Fix now:** `FakeUserNotificationCentering` gains a stubbed `add` error; a test that a failing `add`
returns normally and the next completion still posts and arms its token. RED under ADD-tryBang (with
R18-G1's gate, reliably).

### R18-T2 — No test sends `.notDetermined` through the notifier (stage-2, low)

(T.) AC-10. `handleLiveCompletion` delivers only `== .authorized`; only `.authorized` and `.denied`
ever reach it. **Executed:** AUTH-notDenied (`!= .denied`) and AUTH-notDeterminedToo → both GREEN.
Reachable: a live completion can fire while the first request's prompt is still unanswered (the flag
comment says that request "stays open while the system prompt is unanswered"). Whether macOS would show
a notification in that state is unverified platform behaviour; the suite's own measure (a post, an
armed token) differs.

**Fix now:** run `declinedAuthorizationDeliversNothing` over `[.denied, .notDetermined]`; RED under
both AUTH mutants.

### R18-Q1 / R18-N2 — Sibling barrier docs contradict the round-17 finding (stage-2, low, doc)

(Q filed R18-Q1; S filed N2.) The rewritten doc of `secondManualStartDuringAHeldPermissionRequestDoesNotRequestAgain`
says, from runs, that the catch rests on the *wait*, not on start order. Four sibling barriers with the
same shape — `NotificationManagerTests.observeIgnoresCommandOrigin`,
`observeDoesNotRequestPermissionOnChainedFocusStart`, `SessionFlowIntegrationTests.overtimeActionsDoNotNotifyAgain`,
`SoundPlayerTests.commandOriginNeverSounds` — say the barrier works "only because" the main executor
starts Tasks FIFO; `SoundPlayerTests.mutedSilencesSound` states FIFO as fact with no PREMISE label.
`dcffd6a` kept them as "already stated as premises" — which checked the label, not the meaning, and was
not even true of `mutedSilencesSound`.

**Fix now (reword, no new runs — user's choice):** "only because" → sufficient, not shown necessary,
each pointing to the held-permission test's run evidence; label `mutedSilencesSound`'s premise.

### R18-Q2 — The new PREMISE overstates, and names the wrong lever (stage-2, low, doc)

(Q.) The doc says a fake moved off the main actor "**would** let the barrier's post land first" — no
run showed it, and the round-17 record said "could"; the outcome would be a race. And
`PermissionHoldingNotificationCentering`'s "Keep it `@MainActor`" names the fake, but
`UserNotificationCentering` is itself `@MainActor` — deleting the fake's attribute changes nothing; what
would move it off is the protocol's isolation or a `nonisolated` witness (Swift 6.0 language mode).

**Fix now:** "would" → "could"; name the protocol's `@MainActor` (or a `nonisolated` witness) as the
lever, and put the one-sentence warning on `UserNotificationCentering`.

### Observed, not filed

- **The one-shot is per process, not per install.** `hasRequestedPermission` is instance state; after
  a decline, a relaunch's first manual start calls `requestAuthorization` again. That AC-10 still holds
  across launches rests on macOS not re-prompting after a recorded answer — reasoned, never run against
  the real app, already labelled unverified. (Q.) Consider scoping the doc to "within a launch" in the
  sweep.
- **AUTH-provisionalToo GREEN — not a gap:** macOS grants `.provisional` only when requested, and the
  app requests `[.alert]` only (`requestPermissionIfNeededRequestsAlertOnly`). `.ephemeral` is
  unavailable on macOS (compile error). (T.)
- **Every other `UserNotificationCentering` answer is driven:** `requestAuthorization` granted /
  declined / throwing; `setNotificationCategories` (CAT-noRegister RED); `setDelegate` (DEL-unset RED,
  6 tests). (T.)
- `requestPermissionIfNeededIsOneShot`'s title says "lazy", which it does not assert — pre-existing. (Q.)
- Task-file frontmatters still `status: "todo"` vs `tracker.md` all `done` — unchanged since round 13.

### Deferred (carried forward in `spec.md` §8, owner Andrii R)

- **[R2-F16]** `NotePromptModel.refresh()`'s per-session actor round-trip — unchanged.
- **Focus-picker start-button binding** (R9-F9 residual) — `sad.md` §11 / spec §8.
- **The notification-center delegate methods' bodies** (R10-F1 residual, wording per R11-F6) —
  `sad.md` §11 / spec §8.

## Verified clean (do not re-litigate in round 19)

- **RED at HEAD**: REQ-reaskOnDecline, REQ-reaskOnThrow, AW3-flagAfterAwait, BAR-reorder + AW3,
  BAR-yieldOnly + AW3, CAT-noRegister, DEL-unset, TAP-idGate, F5-noGenGate, NM-armAfterAdd,
  NM-clearAfterPermission, TF-unwire (same three tests as rounds 14–17), REQ-tryBang (3 of 4 runs —
  R18-G1). **GREEN**: BAR-dropAll + AW3 (the documented false green), AUTH-provisionalToo (not a gap),
  AUTH-notDenied / AUTH-notDeterminedToo (→ R18-T2), ADD-tryBang / ADD-disarmOnFail (→ R18-T1).
- `stubbedRequestAuthorizationError`: thrown after counting; default `nil`; none of the fake's 27
  other users changes behaviour; the parameterisation is sound (nested `Sendable` enum, per-case fresh
  fake, per-case message).
- Boundaries: `FocusCore/Sources` imports `Foundation` only; no store write, logger, network or
  `UserDefaults` path; no line-number citation added.

## Resolution

All six findings resolved via `AskUserQuestion` (Andrii R, 2026-09-26), one grouped call of four
questions: **R18-S1 "Fix now"**; **R18-G1 "Fix now"**; **R18-T1 + R18-T2 "Fix both now"**;
**R18-Q1 / N2 / Q2 "Reword, no new runs"**. **None deferred, none dismissed.**

## Gate

**CHANGES REQUESTED** — R18-S1 is stage 1 and must close before ship; all return to `implement`. Order
(the doc batch last):

1. **R18-G1** — the gate: `test-app` fails on a crashed/restarted runner. Proved with a crashing
   mutant.
2. **R18-T1 + R18-T2** — stubbed `add` error + test; `declinedAuthorizationDeliversNothing` over
   `[.denied, .notDetermined]`. Each RED under its mutants.
3. **R18-S1** — the AC-10 integration test declines, asserts the title, waits boundedly. RED under a
   title-dropping mutant.
4. **R18-Q1 / N2 / Q2** — the doc sweep, after batches 1–3: the four sibling barrier premises and
   `mutedSilencesSound`; the held-permission test's PREMISE ("could"; the protocol as the lever);
   `PermissionHoldingNotificationCentering`'s and `UserNotificationCentering`'s docs; optionally
   "within a launch" on `hasRequestedPermission`. Grep by meaning ("only because", "FIFO", "start in",
   "would", "`@MainActor`", "never asks again") across `App/`, `sad.md`, `spec.md`, `tasks/`,
   `tasks.json`, `docs/user-guide`, `docs/troubleshooting`, `README.md`.

Re-review the changed surface afterward — **round 19**.

The signal, stated plainly. The chain is intact for an eighteenth round and every round-17 fix closed,
confirmed by run. But this round's findings are no longer about the fix pass: **five of six are
pre-existing**, found because round 17's rule ("drive every answer a fake can give") was applied across
the whole notifier, and one (R18-G1) is in the gate itself. That is the rule working as intended, and
also a sign the remaining surface is being exhausted: after these land, every answer of every
`UserNotificationCentering` method production branches on has a test, and a crashed case can no longer
pass the gate.
