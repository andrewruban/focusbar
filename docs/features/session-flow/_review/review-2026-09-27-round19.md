# Review — session-flow — round 19 — 2026-09-27

**Verdict: CHANGES REQUESTED** — **five stage-1 findings** (one medium: a probable AC-05 defect in
production code), plus stage-2 findings (all low). This round traced every AC **clause by clause** for
the first time; every stage-1 finding below is pre-existing and was invisible to the per-AC trace of
rounds 1–18.

| | |
|---|---|
| Scope | `git diff e9f07ab7..HEAD` on `sdd/session-flow` at `004b597` — round 19, re-reviewing the whole feature diff after the round-18 fix pass (`0ae03ff..004b597`: `e330420`, `0510ba9`, `7584a11`, `004b597`, each read individually) |
| Reviewers | three clean-context `sdd:reviewer` passes (opus, parallel, independent) — the round-18 fixes were written in the orchestrating session, so the verdict rests on these: (1) stage-1 **clause-by-clause trace of all 16 ACs** (one table per AC, each clause mapped to the assertion that reads it), per-finding verdicts on round 18, the gate; (2) stage-2 quality/robustness/doc honesty (read-only); (3) test and **gate** adequacy by execution — 20 mutants, 8 gate-bypass probes (G1–G8), 5 clean runs, 10 flake runs |
| Gate | `make vet` → exit 0 (2 s); `make test` → exit 0 (39 s; app testing phase 31.2 s). **FocusCore 89 / 16 · FocusData 63 / 12 · app bundle 509 tests / 75 suites / 604 cases** (30 parameterised / 125 cases), read from `.build/app-tests.xcresult`; `check-test-run: no test-host restart`. Delta from round 18: +1 test / +2 cases (`failedPostIsSwallowedAndTheNextCompletionStillPosts`; `declinedAuthorizationDeliversNothing` 1 → 2 cases) |
| Gate stability | 6/6 clean runs green (stage-1 1/1; test-adequacy 5/5 — 4 direct: 52.8 s cold, 37.8 / 33.6 / 33.4 s; 1 `make test-app`: 47 s), 509 / 604 each, 0 restart lines. Flake runs: `failedPostIsSwallowedAndTheNextCompletionStillPosts` 5/5, `deniedPermissionNeverBlocksSoundOrNoteEligibility` 5/5 — 0 % |
| NFR §6 | Not re-measured (no measured path changed); round-7 values stand. Notification delivery still **unmeasured** |
| Isolation proof | Worktree `wt19` at `004b597`; every build through a script that aborts unless `pwd -P` and `git rev-parse --show-toplevel` equal it; own DerivedData for direct runs; `caffeinate -dims` + `timeout -s KILL 600`; single-match mutants restored with `git checkout -- .` and an asserted empty porcelain; the 9 `default.store*` and both `defaults export` md5s byte-identical before/after; only `wt19` removed, `c73f320` untouched, main tree porcelain empty at `004b597`. **Left behind:** `~/Library/Developer/Xcode/DerivedData/FocusBar-dntuncigdzaqbzernukvxdmxlmrh` (from the `make test-app` runs — the reviewer's removal was denied by the permission classifier; left for the user) and 14 `FocusBar-2026-09-27-*.ips` crash reports (deliberately crashing mutants/probes) |

## Trace summary

**The artifact chain is intact for a nineteenth round** (7 US → ≥1 AC + a §6 flow; 16 ACs → `tasks.json`
→ code → ≥1 test; T1–T16 `done`; UI ACs → hosted/view tests; no `added-by-fix`). **Below AC level**,
the clause trace found clauses that no assertion reads:

| AC | Clause | Status |
|---|---|---|
| AC-01 | menu-bar title format unchanged, **never carries the intent** | not asserted (every menu-bar test starts with `title: nil`) → R19-S4 |
| AC-05 | a removed name **never appears in autocomplete again** | store/settings-model only; no test reads the popover picker after a removal — and the code path is **probably wrong** → R19-S1 |
| AC-07 | break-end notification carries **Start Next** | only the category **id** is asserted; its registered actions nowhere → R19-S2 |
| AC-10 | the **note prompt** continues to work | proxy (`recordedSessions.count == 1`) → R19-S5 |
| AC-14 | intent carried "across **any number** of intervening breaks" | one hop only → R19-S3 |
| AC-15 | an edit "**while that chained focus is running**"; the change "**stated** as applying from the next segment" | the test edits during the preceding break and never asserts the note → R19-S3 |
| AC-12 | Save click | proxy — already recorded debt in `sad.md` §11 (not re-filed) |

Every other clause of every AC has an assertion that reads it (per-AC tables in reviewer 1's report;
e.g. AC-02 all three clauses, AC-04 all four, AC-08 all five, AC-11 all five).

## Round-18 per-finding verdicts

| # | Verdict | Evidence |
|---|---|---|
| R18-G1 | **CLOSED** (residual → R19-G1) | **Executed:** REQ-tryBang's exit-0 false pass recurred in **6 of 7** runs (3/4 direct, 3/3 via `make`; one `make` run lost **two** cases, 602/604, still "Passed") — **the check failed every one**. ADD-tryBang 4/4 caught (xcodebuild exit 65). Probes G1–G7 (crash in the last test, in a last parameterised case, in a `deinit`, in a `defer`; `exit(0)` mid-run and last; `.timeLimit` overrun) all fail the gate. G8 (`atexit { abort() }`) passes it → R19-G1. Fails closed on a missing bundle or an `xcresulttool` error |
| R18-T1 | **CLOSED** | ADD-tryBang → "Crash: FocusBar at …failedPostIsSwallowedAndTheNextCompletionStillPosts" 4/4 |
| R18-T2 | **CLOSED** | AUTH-notDenied, AUTH-notDeterminedToo → RED at the `.notDetermined` case (a post; "must arm no token") |
| R18-S1 | **CLOSED** (focus-intent clause) | TITLE-drop RED at the new title `#expect` — **and** at `emittedRecordUsesCombinedWrite` and `completedFocusSurvivesRelaunchFieldForField`, so the live path's title has three guards. The note-prompt half of that row stays a proxy → R19-S5. The new "not asked again after declining" `#expect` cannot fail → R19-Q3 |
| R18-Q2 | **CLOSED** | "could … reasoned, not run"; the protocol named as the lever; `UserNotificationCentering` carries the warning |
| R18-Q1 | **CLOSED-WITH-NEW-DEFECT → R19-Q1** | "only because" gone, but the rewrite states an unbacked *sufficient* condition |
| R18-N2 | **CLOSED** for `mutedSilencesSound`; sweep incomplete → R19-Q2 |
| Batch order | **CLOSED** | build → tests → test → comments only |

## Findings and resolutions

All resolved with the user (Andrii R) via `AskUserQuestion`, 2026-09-27, one grouped call of four
questions: **all "Fix now"**. None deferred, none dismissed. Citations by symbol. S = stage-1 reviewer,
Q = stage-2, T = test/gate adequacy.

### R19-S1 — AC-05: a removed name probably stays in an already-loaded picker (stage-1, MEDIUM)

(S; reasoned from code, not run in the app.) AC-05: once removed, a name "never appears in autocomplete
again"; §6.1's abuse case is a sensitive name on a shared screen. `FocusPickerView` loads names only in
`.task { await model.loadRecentTaskNames(from:) }`, and its model is `@State` (kept across re-renders);
`menuBar.onWillShowPopover` refreshes only the pending notice and `notePrompt`; and
`MenuBarController.onWillShowPopover`'s own doc says `NSPopover` keeps its hosted content alive, so
`.task` is not a reliable open signal after the first open. Scenario: idle → open the popover (names
load) → Settings → remove "Client X" → reopen (still idle) → type "Cl" → "Client X" suggested until the
picker is rebuilt (next focus start, or relaunch). No test drives removal → popover suggestions.

**Fix now:** a RED test first — remove through the store, then assert the already-hosted picker's
suggestions no longer include the name (through the pre-open path). Then reload the recent names in the
pre-open hook alongside `notePrompt.refresh()` (or give the picker a refresh seam the hook calls). If the
running app can be driven, confirm the stale suggestion before the fix; otherwise say it was not.

### R19-S2 — AC-07: the break-end notification's actions are asserted nowhere (stage-1, low)

`categoriesRegisteredAtInit` checks the `overtime` and `awaitingBreak` categories only;
`awaitingFocusCompletionRequestsFocusCategory` checks the id. Registering `awaitingFocusCategory` with no
or the wrong action ships green (reasoned; tap tests pass identifiers directly). Action titles ("Start
Break" / "Start Next") are unasserted too. **Fix now:** extend `categoriesRegisteredAtInit` to
`awaitingFocus` and the titles; RED under a mutant that empties that category's actions.

### R19-S3 — AC-14 / AC-15: one hop only; the edit is not made while the chained focus runs (stage-1, low)

`autoStartInheritsAcrossInterveningBreaks` and `chainedCompletionNeverRecordsAgain` never reach a second
chained focus; `inheritedIntentUnaffectedByMidChainRhythmEdit` commits during the break, not "while that
chained focus is running", and never asserts the next-segment note. Reasoned survivors: clearing the
inherited intent when a chained focus completes (chain dies after one hop); clearing `displayedIntent`
in `applyCommittedSettings` (a later tick recomputes it). **Fix now:** focus → break → chained → break →
chained #2, asserting its intent and its record's title; and a rhythm commit *during* the chained focus,
asserting `displayedIntent` before any tick and the pending next-segment note. Each RED under its
mutant.

### R19-S4 — AC-01: "the menu-bar title never carries the intent" (stage-1, low)

Every `MenuBarControllerTests` case starts with `title: nil`; the clause rests on
`TitleFormatter.attributedTitle(for: TimerState)`'s signature only. **Fix now:** start a titled focus and
`#expect` the status item's title does not contain it; RED under a mutant that appends
`controller.displayedIntent` in `syncTitle`.

### R19-S5 — AC-10: "the note prompt continues to work" is a proxy (stage-1, low)

`deniedPermissionNeverBlocksSoundOrNoteEligibility` stops at `recordedSessions.count == 1`. Very low risk
(`NotePromptModel` has no notification dependency). **Fix now:** refresh a `NotePromptModel` over the
same store and `#expect` it offers the declined flow's session.

### R19-T1 — A failed note-status read must not re-offer a noted session (stage-2, low; data loss)

(T.) AC-12 (skip permanent), AC-13, §7 note-loss 0. `NotePromptModel.refresh()` falls back to
`?? true` ("resolved") when `noteResolutionStatus` throws; no fake ever throws there. **Executed:**
NP-resolveReadFailOffers (`?? true` → `?? false`) → full bundle GREEN 509/604. Not equivalent — a probe
test passes on HEAD and fails under it: the noted session is offered again, and Skip then writes
`attachNote(nil)`, which `SessionEnrichmentStore.attachNote` stores as `noteText = nil` — the saved note
is wiped. **Fix now:** a store fake whose `noteResolutionStatus` throws; a test that a failed read
offers no prompt and leaves an existing note intact; RED under NP-resolveReadFailOffers.

### R19-G1 — The crash check's header claims more than it catches (stage-2, low)

(T executed G8; Q reasoned the same class.) `atexit { abort() }` (a crash at test-host teardown) →
xcodebuild exit 0, check exit 0, all 605 cases passed; the `.ips` confirms the abort. No case is lost
and no production code registers exit handlers, so it is a residual, not a live hole. **Fix now
(wording):** the script header and the `Makefile` comment say it fails when the test host was
**restarted**, name the teardown residual, and label the CI runner's Xcode as not run against.
`NotificationManagerTests.failedPostIsSwallowedAndTheNextCompletionStillPosts`'s doc ("a crash here fails
`make test` even when xcodebuild reports success") is scoped the same way.

### R19-G2 — The report-evidence script runs app tests with no crash check (stage-2, low)

(Q.) `scripts/reports/collect-evidence.sh` runs its own `xcodebuild test … -resultBundlePath "$XCRESULT"`
and writes "(PASS)" on exit 0 — the false pass R18-G1 closed elsewhere would reach a part report as
measured evidence. `ci.yml`'s edited comment still says reports "collect" CI's `.xcresult` ("monthly" is
stale too; reports are numbered parts). **Fix now:** run `scripts/check-test-run.sh "$XCRESULT"` after
that run (fail → `FAILURES=1`, "(FAIL — test host restarted)"); correct the `ci.yml` bullet.

### R19-Q1 — The round-18 premise rewrite states an unbacked sufficient condition (stage-2, low, doc)

(Q and S, independently.) `observeIgnoresCommandOrigin`: "the control's delivery proves the sut's Task
already ran **if** both run the same pipeline without ever leaving the main actor";
`observeDoesNotRequestPermissionOnChainedFocusStart`: "proves … **if** a regressed sut would take the same
main-actor path". Staying on the main actor says nothing about order; the commit meant *required*. The
CLAUDE.md "a fix introduces a fresh instance of its own class" pattern, in the orchestrator's own
round-18 edit. **Fix now:** "requires" the main-actor pipeline (necessary); FIFO start order *or* the
wait's suspension is sufficient — not shown necessary.

### R19-Q2 — Two FIFO statements left unlabelled (stage-2, low, doc)

(S.) `SessionFlowIntegrationTests.firstTickAfterReconcileIntoOvertimeIsSilent`'s doc ("observer Tasks
start in fan-out order …") and the second half of `overtimeActionsDoNotNotifyAgain`'s doc ("enqueued …
right behind the notifier's, so one further drained main-actor Task puts its play in the list too") —
the latter in the very block round 18 edited. **Fix now:** label both PREMISE (sufficient, not shown
necessary), as `mutedSilencesSound` now is.

### R19-Q3 — An `#expect` that cannot fail, messaged as an AC-10 clause (stage-2, low)

(Q.) In `deniedPermissionNeverBlocksSoundOrNoteEligibility`, `#expect(requestAuthorizationCallCount == 1,
"AC-10: the Engineer is not asked again after declining")` — no second manual focus start follows the
decline (`finishOvertime` is not a `.command` arrival at `.focus`), so REQ-reaskOnDecline leaves it
green. **Fix now:** add a cancel + a second manual start before it, so it can fail (RED under
REQ-reaskOnDecline); otherwise reword.

### Observed, not filed

- **NP-historyFailKeepsStale** (drop `pendingSession = nil` on a history-read failure) survives; judged
  harmless — the stale prompt was set from an earlier successful read, only this model writes notes and
  clears the prompt on success, and no AC says which behaviour is right. (T.)
- A hang with no `.timeLimit` never returns green (xcodebuild never exits) — reasoned. (T.)
- Concurrent `make test` runs in one checkout now collide on the fixed bundle path → spurious reds, not
  false greens; shared DerivedData already made that unsafe. (Q.)
- `sounded = eventually { playCount == 1 }` would not catch a late second play; `SoundPlayerTests` covers
  double play. (Q.)
- After a failed post the token stays armed on a never-posted id — harmless, unasserted (noted round 15). (Q.)
- `declinedAuthorizationDeliversNothing`'s title says "other than .authorized" but runs 2 of 3 macOS
  values; `.provisional` accepted as not a gap in round 18. (Q.)
- User-facing docs say "never asks again" unqualified while `hasRequestedPermission` scopes the one-shot
  to a launch; Apple's documented no-reprompt behaviour backs the user wording. (Q.)
- Task-file frontmatters still `status: "todo"` vs `tracker.md` all `done` — unchanged since round 13.

### Deferred (carried forward in `spec.md` §8, owner Andrii R)

- **[R2-F16]** `NotePromptModel.refresh()`'s per-session actor round-trip — unchanged.
- **Focus-picker start-button binding** (R9-F9 residual) — `sad.md` §11 / spec §8.
- **The notification-center delegate methods' bodies** (R10-F1 residual, wording per R11-F6) — `sad.md`
  §11 / spec §8.
- **AC-12 Save click** — `sad.md` §11 (proxy; unchanged).

## Verified clean (do not re-litigate in round 20)

- **RED at HEAD**: ADD-tryBang (4/4), REQ-tryBang (7/7 via the check), AUTH-notDenied,
  AUTH-notDeterminedToo, TITLE-drop (3 tests), AW3-flagAfterAwait, REQ-reaskOnDecline, TAP-idGate,
  NM-armAfterAdd, TF-unwire, SND-muteReadFailsClosed, FANOUT-onlyOnLandedWrite,
  TITLE-writeOnFailedRecord; gate probes G1–G7.
- **Every `UserNotificationCentering` answer production branches on** has a driving test (permission
  granted / declined / throwing; status authorized / denied / notDetermined; `add` throwing). One layer
  out: mute-read failure, record-write failure (fan-out, title gate), title-write failure — all covered;
  `noteResolutionStatus` throwing is the one gap (R19-T1).
- **The gate change**: `check-test-run.sh` committed `100755`, fails closed, no SIGPIPE hazard; root
  `.build/` holds only the bundle; CI's check skipped on a prior failure (correct) and the artifact still
  uploads (`if: always()`).
- Boundaries: `FocusCore/Sources` imports `Foundation` only; no store write outside the coordinator; no
  line-number citation added. `CLAUDE.md`'s "The gate" is not made wrong by the crash check.

## Resolution

All findings resolved via `AskUserQuestion` (Andrii R, 2026-09-27), one grouped call of four questions:
**R19-S1 "Fix now"**; **R19-S2…S5 "Fix all four now"**; **R19-T1 "Fix now"**; **R19-G1/G2, Q1–Q3 "Fix all
in the last batch"**. None deferred, none dismissed.

## Gate

**CHANGES REQUESTED** — five stage-1 findings must close before ship. Order (the doc batch last):

1. **R19-S1** — RED test for the stale suggestion, then the pre-open reload (the one production change).
2. **R19-T1** — the throwing note-status fake + test.
3. **R19-S2, S3, S4, S5** — the four clause tests, each RED under its mutant; **R19-Q3** folded into the
   S5 edit (same test).
4. **R19-G2** — `collect-evidence.sh` runs the check (script change).
5. **R19-G1, Q1, Q2** + the sweep — wording, after batches 1–4: the checker header, `Makefile` comment,
   `ci.yml` bullet, the two premises, the two FIFO labels, the ADD test doc; plus any doc the R19-S1 fix
   makes false (`FocusPickerView`'s "loaded once", `onWillShowPopover`'s comments, `sad.md` Flow for
   AC-05, user guide). Grep by meaning.

Re-review the changed surface afterward — **round 20**.

The signal, stated plainly. Rounds 1–18 traced ACs to tests; round 19 traced **clauses** to
**assertions**, and that found the first probable production defect in many rounds (R19-S1) plus four
unread clauses. That is the right place to have looked, and it should be done once per feature, not per
round: once these land, every clause of every AC has an assertion that reads it, or a recorded proxy.
