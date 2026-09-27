# Review — session-flow — round 20 — 2026-09-27

**Verdict: CHANGES REQUESTED** — one stage-1 finding (low) and five stage-2 findings (all low), every
one of them about round 19's fix pass: the AC-05 fix is sound in shape but not yet tight, and several
round-19 docs overstate what was run.

| | |
|---|---|
| Scope | `git diff e9f07ab7..HEAD` on `sdd/session-flow` at `7ac7086` — round 20, re-reviewing the whole feature diff after the round-19 fix pass (`004b597..7ac7086`: `5e7e290`, `2e770d8`, `a99fef7`, `7f030ae`, `7ac7086`, each read individually) |
| Reviewers | three clean-context `sdd:reviewer` passes (opus, parallel, independent) — the round-19 fixes were written in the orchestrating session, so the verdict rests on these: (1) stage-1 AC-level trace of the whole chain + **clause-by-clause for the eight ACs the pass touched** (AC-01/05/07/10/12/13/14/15), per-finding verdicts, gate; (2) stage-2 quality/concurrency/doc honesty (read-only); (3) adequacy by execution — 19 mutants + 5 probe runs, each run's test count asserted (round 19's zero-test lesson), 4 clean runs, 15 flake runs |
| Gate | `make vet` → exit 0 (2 s); `make test` → exit 0 (37 s; app testing phase 29.7 s). **FocusCore 89 / 16 · FocusData 63 / 12 · app bundle 514 tests / 75 suites / 609 cases** (30 parameterised / 125 cases), from `.build/app-tests.xcresult`; `check-test-run: no test-host restart`. Delta from round 19: +5 tests / +5 cases, all five named and passing (`removedNameIsNoLongerSuggestedAfterTheNextPopoverOpen`, `failedStatusReadOffersNoPromptAndKeepsTheNote`, `titleNeverCarriesTheIntent`, `inheritedIntentSurvivesASecondHop`, `rhythmEditDuringTheChainedFocusKeepsItsIntentAndFlagsTheNextSegment`) |
| Gate stability | 5/5 clean runs (stage-1 1/1; adequacy 4/4 — 50 s cold, 35 / 33 / 32 s), 514 / 609 each, 0 restarts. Flake runs, one process each, each bundle asserted to hold exactly that one case: `removedNameIsNoLongerSuggestedAfterTheNextPopoverOpen` 5/5, `deniedPermissionNeverBlocksSoundOrNoteEligibility` 5/5, `inheritedIntentSurvivesASecondHop` 5/5 — 0 % |
| NFR §6 | Not re-measured; round-7 values stand. Notification delivery still **unmeasured** |
| Isolation proof | Worktree `wt20` at `7ac7086`; builds only through a script that aborts unless `pwd -P` and `git rev-parse --show-toplevel` equal it; direct `xcodebuild` with own `dd20`/`spm20` (no `make test-app`, so **no new `~/Library/Developer/Xcode/DerivedData` folder**); single-match mutants restored with `git checkout -- .` + asserted empty porcelain; probes appended only in the worktree; 9 `default.store*` + both `defaults export` md5s identical before/after; only `wt20` removed; main tree porcelain empty at `7ac7086`. Left behind: one `FocusBar-2026-09-27-124655.ips` (the deliberate ADD-tryBang crash) |

## Trace summary

**Intact for a twentieth round** at AC level (7 US → ≥1 AC + a §6 flow; 16 ACs → `tasks.json` → code →
test; no `added-by-fix`; UI ACs → hosted/view tests). **Clause level, for the eight touched ACs: every
clause round 19 listed as unread is now read by an `#expect`/`#require`** (AC-01 menu-bar title,
AC-05 autocomplete after removal, AC-07 Start Next, AC-10 not-asked-again and note prompt, AC-13
failed status read, AC-14 second hop and each chained record, AC-15 edit during the running chained
focus and the next-segment statement). No clause regressed. AC-12's Save click remains the recorded
proxy (`sad.md` §11). **One residual on AC-05's newly read clause** — R20-S1.

## Round-19 per-finding verdicts

| # | Verdict | Evidence |
|---|---|---|
| R19-S1 | **CLOSED-WITH-NEW-DEFECT → R20-S1, R20-T1, R20-T2** | Wiring confirmed end to end: `MenuBarController.togglePopover` calls the hook right before `popover.show`; the hook bumps synchronously; both swaps share one `PopoverOpenSignal`; `PopoverView.focusPicker` reads its count in `body`. **Executed:** RELOAD-plainTask, HOOK-noBump, SIGNAL-splitSecond, ID-zero → RED at the test's `withdrawn` expectation (ID-zero also at `persistenceAwareForwardsEveryInput`). The placeholder popover (`popoverOpens: nil`) reaches the Engineer only before the first swap, with a no-op store and no hook — it can never suggest a name |
| R19-T1 | **CLOSED** | NP-resolveReadFailOffers → RED at both expectations ("got [Optional("kept"), nil]") |
| R19-S2 | **CLOSED** | CAT-emptyFocus → RED ("a break's end must offer Start Next") |
| R19-S3 | **CLOSED** | CHAIN-dropAfterHop → RED (display and record at chained #2); RHYTHM-clearsIntent → RED |
| R19-S4 | **CLOSED** | TITLE-appendIntent → RED ("shows '￼ 25:00 client x'") |
| R19-S5 | **CLOSED** | real `NotePromptModel` `#expect`; no production mutant targets it, as the commit says |
| R19-Q3 | **CLOSED** | REQ-reaskOnDecline → RED in the integration test ("asked 2 times") |
| R19-G1 | **CLOSED** (doc attribution → R20-Q2) | header scoped to "RESTARTED", teardown residual and CI caveat named |
| R19-G2 | **CLOSED** | check inside an `if`, safe under `set -e`; `ci.yml` corrected |
| R19-Q1, Q2 | **CLOSED** | premises say "REQUIRES … sufficient"; two FIFO statements labelled |
| Batch order | **CLOSED** | fix → test → tests → script → docs |

## Findings and resolutions

All resolved with the user (Andrii R) via `AskUserQuestion`, 2026-09-27, one grouped call of three
questions: **all "Fix now"**. None deferred, none dismissed. S = stage-1 reviewer, Q = stage-2, T =
adequacy by execution.

### R20-S1 — A removed name is still rendered for a moment on reopen (stage-1, low)

(S reasoned; Q observed; T measured.) AC-05, §6.1. The reload is asynchronous — an actor read — but
`togglePopover` shows the popover straight after the bump, and the picker's `@State` model keeps both
the typed title and the old `recentTaskNames` across opens. **Executed (T, PROBE-FIRSTFRAME, in a test
window):** at HEAD the stale row is still rendered when `hook()` returns (height 215 vs 194) and is
withdrawn 5.9 ms later. Only visible if a prefix was left typed. The natural removal workflow hits
it: type "cl" → Settings… (the transient popover closes, keeping "cl") → remove → reopen.
**Fix now (the user's choice — gate by reload id):** each load records the open it belongs to; the
picker shows suggestions only when its names were loaded for the current `namesReloadID`. RED first:
the suggestion is gone on the first layout after the hook, with no wait.

### R20-T2 — A cancelled load still writes its result (stage-2, low, latent)

(T, by probe; Q reasoned.) `FocusPickerModel.loadRecentTaskNames(from:)` assigns after its `await` with
no cancellation check. **Executed (PROBE-a, a store fake whose read is held):** open N's load reads
["client x"] and is held → remove → open N+1 loads [] → release N → the cancelled load **restores
"client x"**. Unreachable today — `SessionEnrichmentStore.recentTaskNames()` does not suspend inside
the actor, so same-priority loads complete in order (reasoned, not run) — but one `await` inside that
method would make it live. **Fix now:** folded into R20-S1's gate (a load for an older open never
shows), plus a cancellation check; pinned by a held-store test like PROBE-a.

### R20-T1 — The AC-05 test can pass for the wrong reason (stage-2, low–medium)

(T executed; Q reasoned.) `removedNameIsNoLongerSuggestedAfterTheNextPopoverOpen` detects suggestions
only by `fittingSize.height <= baseline`, and never re-types after the reopen. **Executed:**
HT-clearTitleOnOpenNoReload (plain `.task` + clear the typed title on each open) → **full bundle GREEN
514/609** — a real regression (a probe that re-types "cl" is RED under it). HT-hideHeaderOnOpenNoReload
(contrived) is GREEN too. **Fix now:** seed a second name that must stay suggested ("clover"), check
the field still reads "cl" after reopen, re-type "cl", and require exactly one suggestion row. RED
under HT-clearTitleOnOpenNoReload, RELOAD-plainTask and HOOK-noBump.

### R20-Q1 — Four test docs present reasoned survivors as executed (stage-2, low, doc)

(Q.) `MenuBarControllerTests.titleNeverCarriesTheIntent` ("appending the displayed intent … passed the
full bundle" — the recorded TITLE-appendIntent run also broke `RestoreLatencyTests`, so it did not);
`SessionControllerIntentInheritanceTests`' two new docs ("passed the full bundle", "passed");
`categoriesRegisteredAtInit` ("passed the full bundle"). Round 19's record called each reasoned.
**Fix now:** "reasoned to pass", and the menu-bar one names the `RestoreLatencyTests` break.

### R20-Q2 — A checker result attributed to the wrong round (stage-2, low, doc)

(Q; S observed.) `failedPostIsSwallowedAndTheNextCompletionStillPosts`' doc says, under "round 19's runs",
that `check-test-run.sh` "flagged the restart as well". That was round 18's run (commit `0510ba9`);
round 19's ADD-tryBang runs went through `xcodebuild` only. (Round 20's ADD-tryBang run: check exit 1,
restart logged — so the claim is true, just misattributed.) **Fix now:** attribute it.

### R20-Q3 — The R19-S1 defect's cause is stated as fact (stage-2, low, doc)

(Q.) `sad.md` Flow H, `PopoverOpenSignal`'s doc, `FocusPickerView.namesReloadID`'s doc and the test's
doc say a plain `.task` "runs once" / "loaded the names only once" in a reopened popover. Nobody drove
the app; the RED test's content sits in a window never closed, where a plain `.task` trivially never
re-runs. `MenuBarController.onWillShowPopover`'s own doc says only "not a reliable signal". **Fix
now:** label the cause reasoned from that doc, not reproduced in the app, in the same sentences that
label the fix.

### Observed, not filed

- **BUMP-afterAwaits** (bump moved after the hook's awaits) GREEN — equivalent: the reload is async
  either way (5.9 ms vs 6.8 ms to withdraw); no doc claims the name is gone before `show`. R20-S1's gate
  makes the ordering moot. (T.)
- **SIGNAL-splitFirst** GREEN — equivalent: the first swap's content is replaced before any Settings
  window exists. (T.)
- **PISO** (removal while a focus runs, then idle): PROBE-b passes at HEAD and under RELOAD-plainTask —
  the picker is rebuilt on return to idle, so it works by rebuilding, not by the fix. (T.)
- Opening in a non-idle state tracks nothing; a bump while idle re-evaluates `PopoverView.body`, and
  `@State` keeps the typed text (a throwaway `FocusPickerModel` is allocated each time). No retain
  cycle in the hook. (Q.)
- `collect-evidence.sh` reports "(FAIL — test host restarted)" also when the checker fails closed on a
  missing bundle — cosmetic; legacy, by-hand script. (Q.)
- `NotePromptModel.refresh`'s `?? true` has no in-code "why"; the reasoning lives in the R19-T1 test's
  doc. (Q.) Folded into R20-S1's batch if that symbol is touched; otherwise left.
- `ci.yml`'s "never yet run on this runner's Xcode" holds — `sdd/session-flow` has no remote branch. (Q.)
- Task-file frontmatters still `status: "todo"` vs `tracker.md` all `done` — unchanged since round 13.

### Deferred (carried forward in `spec.md` §8, owner Andrii R)

- **[R2-F16]** `NotePromptModel.refresh()`'s per-session actor round-trip.
- **Focus-picker start-button binding** (R9-F9 residual) — `sad.md` §11 / spec §8.
- **The notification-center delegate methods' bodies** (R10-F1 residual) — `sad.md` §11 / spec §8.
- **AC-12 Save click** — `sad.md` §11.

## Verified clean (do not re-litigate in round 21)

- **RED at HEAD**: RELOAD-plainTask, HOOK-noBump, SIGNAL-splitSecond, ID-zero, NP-resolveReadFailOffers,
  CAT-emptyFocus, TITLE-appendIntent, CHAIN-dropAfterHop, RHYTHM-clearsIntent, REQ-reaskOnDecline,
  AW3-flagAfterAwait, TAP-idGate, NM-armAfterAdd, ADD-tryBang (check exit 1, restart logged), TITLE-drop
  (9 tests). GREEN and equivalent: BUMP-afterAwaits, SIGNAL-splitFirst.
- `persistenceAware`'s compile guarantee holds for `popoverOpens`; the memberwise body is pinned by
  `persistenceAwareForwardsEveryInput`.
- The other new round-19 tests are sound (synchronous `TestClock`; bounded waits; the integration
  barrier's `== 2` can only be the second completion; fakes' new switches default off).
- Boundaries: `FocusCore/Sources` imports `Foundation` only; no store write added in `App/FocusBar`; no
  logging/network/`UserDefaults`; no line-number citation added.

## Resolution

All six resolved via `AskUserQuestion` (Andrii R, 2026-09-27): **R20-S1 + R20-T2 "Gate by reload id"**;
**R20-T1 "Strengthen now"**; **R20-Q1/Q2/Q3 "Fix in the last batch"**. None deferred, none dismissed.

## Gate

**CHANGES REQUESTED** — R20-S1 is stage 1. Order (the doc batch last):

1. **R20-T1** — strengthen the AC-05 composition test first (second name, field value, re-type, one
   row); RED under HT-clearTitleOnOpenNoReload and the existing RELOAD-plainTask / HOOK-noBump.
2. **R20-S1 + R20-T2** — RED tests first: (a) no stale suggestion on the first layout after the hook,
   no wait; (b) a held, older load cannot bring a removed name back. Then the id-gated load. Both RED
   before, GREEN after; mutants that drop the gate or the cancellation check RED.
3. **R20-Q1/Q2/Q3** + the sweep — the four "passed" docs, the check-run attribution, the defect-cause
   labels (`sad.md` Flow H, `PopoverOpenSignal`, `namesReloadID`, the test doc), plus any doc batch 2
   makes false. Grep by meaning.

Re-review the changed surface afterward — **round 21**.

The signal, stated plainly. Round 20 confirms the round-19 pass by execution — every claimed mutant
RED, the clause-level trace complete for the touched ACs — and its findings are all refinements of one
fix (R19-S1) and the honesty of its docs. The fix's shape was right; its first version relied on an
async reload racing the popover's first frame. Gating what is shown on what was loaded removes the
race rather than narrowing it.
