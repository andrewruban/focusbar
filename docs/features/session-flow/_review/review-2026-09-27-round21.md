# Review — session-flow — round 21 — 2026-09-27

**Verdict: PASS** — every finding resolved: the one stage-1 finding (R21-S1) closed by a run against
the real app, the three stage-2 findings fixed in `47c8f66` with executed mutants and a green gate.

| | |
|---|---|
| Scope | `git diff a5f56084..HEAD` on `sdd/session-flow` at `a03cffb` — round 21, re-reviewing the whole feature diff after the round-20 fix pass (`940fc68..a03cffb`: `8ebcb86`, `8eaa87a`, `a03cffb`, each read individually) |
| Reviewers | three clean-context `sdd:reviewer` passes (opus, parallel, independent), each confined to its own scratch folder (`r21a/`, `r21b/`, `r21c/`) after round 20's script collision: (1) stage-1 AC-level trace + clause-by-clause AC-03 and AC-05, per-finding verdicts, gate; (2) stage-2 quality/concurrency/UX/doc honesty (read-only); (3) adequacy by execution — 26 mutant runs + 6 probes, every run's test count asserted, 4 clean runs, 12 flake runs |
| Gate (review) | `make vet` → exit 0; `make test` → exit 0 (36 s). **FocusCore 89 / 16 · FocusData 63 / 12 · app bundle 515 tests / 75 suites / 610 cases**; `check-test-run: no test-host restart`. Delta from round 20: +1 test (`cancelledLoadNeverOverwritesANewerOne`) |
| Gate (after `47c8f66`) | `make vet && make test` → exit 0; 515 tests / 610 cases (the fix adds an assertion, not a test); check clean |
| Gate stability | 5/5 clean runs; composition test 6/6 alone, `cancelledLoadNeverOverwritesANewerOne` 6/6 alone — the exact `height() == oneRow` held in all 10; 0 % flake |
| Real app | **Run by hand** (Andrii R, 2026-09-27) on the signed + sandboxed `make run` build at `47c8f66` — see R21-S1 |
| NFR §6 | Not re-measured; round-7 values stand. Notification delivery still **unmeasured** |
| Isolation proof (reviewer 3) | Worktree `r21c/wt` at `a03cffb`; builds only through a script that aborts unless `pwd -P` and `git rev-parse --show-toplevel` equal it; direct `xcodebuild` with `r21c/dd` / `r21c/spm` and a fresh bundle per run — **no new `~/Library/Developer/Xcode/DerivedData` folder**; single-match mutants restored with `git checkout -- .` + asserted empty porcelain; the 9 `default.store*` and both `defaults export` md5s identical before/after; only `r21c/wt` removed; main tree porcelain empty. Left behind: one `FocusBar-2026-09-27-144121.ips` (deliberate ADD-tryBang crash) |

## Trace summary

**Intact for a twenty-first round** at AC level (7 US → ≥1 AC + a §6 flow; 16 ACs → `tasks.json` → code →
test; no `added-by-fix`). **AC-03** (clause by clause): every clause still asserted with the reload-id
gate in place — typing offers matches through the gate at id 0 (`wiredPopoverOffersAutocompleteFromTheRealStore`,
`typingIntoHostedTaskFieldRendersSuggestions`) and after a bump (`removedNameIsNoLongerSuggestedAfterTheNextPopoverOpen`);
up to 5, case-insensitive prefix, most-recent-first, selecting fills the exact name, empty field offers
nothing — model/store level, which the gate (a conjunction) can only narrow. **AC-05**: every clause
asserted, including the first layout after a reopen and a cancelled load. **No path suppresses
suggestions permanently in code** (traced by S and Q, probed by T: a picker rebuilt after several bumps,
a read that throws, the view leaving mid-load, the placeholder popover at id 0 — all recover).

## Round-20 per-finding verdicts

| # | Verdict | Evidence |
|---|---|---|
| R20-S1 | **CLOSED** (reasoned residual → R21-S1, now run) | **Executed:** GATE-drop → RED only at the first-layout check (230 vs 215) — the check depends on the gate; ID-beforeAwait, GATE-ne, GATE-le, GATE-notnil, TASK-id0, TASK-idPlus1, STALE-cache → RED |
| R20-T1 | **CLOSED** | HT-clearTitleOnOpenNoReload, RELOAD-plainTask, HOOK-noBump → RED (the field-value check fired under HT-clearTitle in round 21's run but not round 20's — timing-dependent; the height checks catch it either way) |
| R20-T2 | **CLOSED** (gap → R21-T1) | CANCEL-drop, CANCEL-setNamesOnly → RED |
| R20-Q1, Q2 | **CLOSED** | four "reasoned to pass" docs; check-run attribution to rounds 18 and 20 |
| R20-Q3 | **CLOSED** (sweep miss → R21-Q1, R21-Q2) | labels present on `PopoverOpenSignal`, `namesReloadID`, the test doc, `sad.md` Flow H |
| Batch order | **CLOSED** | test → fix + tests → docs |

## Findings and resolutions

Resolved with the user (Andrii R) via `AskUserQuestion`, 2026-09-27, one grouped call of two questions:
**R21-S1 "You check it in the app"**; **R21-T1/Q1/Q2 "Fix now"**. None deferred, none dismissed.

### R21-S1 — AC-03 after a reopen rested on an unverified SwiftUI behaviour (stage-1, low–medium) — CLOSED BY A REAL-APP RUN

(S; Q and T concurred it was the only open question.) Round 20's gate shows suggestions only from names
loaded for the current open. If SwiftUI did **not** re-run `.task(id:)` inside a reopened `NSPopover` —
the lifecycle `MenuBarController.onWillShowPopover`'s doc calls "not a reliable signal" — the failure
would no longer be stale names (AC-05) but **every** suggestion hidden after the first reopen (AC-03),
until the picker is rebuilt. No test window can show the real popover's lifecycle.

**Resolution — run against the real app** (Andrii R, 2026-09-27, by hand, signed + sandboxed
`make run` build at `47c8f66`, the user's real store): a titled 1-minute focus recorded "client x";
with "cl" typed, the suggestion was offered (3), still offered after closing and reopening (4), and
after a second reopen (5); after removing "client x" in Settings and reopening, it was not suggested at
any point and did not return (7). **All as described.** So `.task(id:)` does re-run in the real
`NSPopover`. Observed by eye: "not at any point" means no visible frame; frame-level timing in the real
popover remains unmeasured. `sad.md` Flow H records the run; its "reasoned, not run against the app"
sentence is replaced. The code docs that say the *original defect* was not reproduced in the app are
unchanged — still true (the run checked the fix, not the pre-fix behaviour).

### R21-T1 — The cancelled-load test did not pin the recorded reload id (stage-2, low, latent) — FIXED

(T executed; S reasoned the same.) `cancelledLoadNeverOverwritesANewerOne` asserted only the names,
which the gate does not filter. **Executed:** CANCEL-setIDOnly (the cancelled path records its id) and
CANCEL-idOrderSwap (id recorded before the cancellation check) → **full bundle GREEN 515/610**. Not
equivalent — a probe through a hosted popover showed both hide every suggestion for the open (height
136 vs one row 157). **Fixed in `47c8f66`:** `#expect(model.loadedForReloadID == 1)`. **Executed:**
both mutants → RED at it ("(model.loadedForReloadID → 0) == 1"); HEAD green (9/9).

### R21-Q1 — Two docs still quoted the pre-gate render condition (stage-2, low, doc) — FIXED

(S and Q, independently.) `SuggestionListView`'s doc and `typingIntoHostedTaskFieldRendersSuggestions`'
doc quoted `if !model.suggestions.isEmpty { … }`; `8eaa87a` edited the next line of the latter and left
the quote. **Fixed in `47c8f66`:** both cite "the condition in `FocusPickerView.body`" by symbol and note
the reload-id gate.

### R21-Q2 — `PopoverView.popoverOpens` said "a single load" (stage-2, low, doc) — FIXED

(Q.) The last place asserting the reopened-popover `.task` behaviour as fact; the round-20 sweep's terms
did not match it. **Fixed in `47c8f66`:** "no per-open reload".

### Observed, not filed

- **Suggestions appear a few ms late on each reopen with a prefix still typed** (the gate hides the
  previous open's names until the new read lands; ~6 ms in the test window). A reopen is not a
  keystroke, so spec §6's ≤50 ms keystroke-to-list target is untouched; the popover already resizes
  after `show` for the notice and note prompt. The real-app run saw the suggestion reappear ("it may take
  a blink") and judged the behaviour as described. (Q.)
- **Equivalent mutants (executed GREEN, argued):** GATE-ge — the loaded id is only ever the captured
  current id and the count only rises, so `>=` ≡ `==`; PV-nilIdMinus1 — the task and the gate read the
  same constant. (T.)
- `taskField.stringValue == "cl"` is timing-dependent under HT-clearTitle; no doc claims it catches
  anything. (Q, T.)
- `8eaa87a`'s "RED first (executed on the unfixed code)" for the cancelled-load test ran with the new
  signature and without the guard — imprecise wording in commit history, not filed. (S.)
- `sad.md` §4 seed 4 says the history is "read in full on each keystroke" (it is read per open) —
  pre-existing, predates this pass. (Q.)
- Task-file frontmatters still `status: "todo"` vs `tracker.md` all `done` — unchanged since round 13.

### Deferred (carried forward in `spec.md` §8, owner Andrii R)

- **[R2-F16]** `NotePromptModel.refresh()`'s per-session actor round-trip.
- **Focus-picker start-button binding** (R9-F9 residual) — `sad.md` §11 / spec §8.
- **The notification-center delegate methods' bodies** (R10-F1 residual) — `sad.md` §11 / spec §8.
- **AC-12 Save click** — `sad.md` §11.

## Verified clean

- **RED at HEAD** (round 21): GATE-drop, CANCEL-drop, CANCEL-setNamesOnly, HT-clearTitleOnOpenNoReload,
  RELOAD-plainTask, HOOK-noBump, ID-beforeAwait, ID-noRecord, GATE-ne, GATE-le, GATE-notnil,
  GATE-positive (breaks the id-0 case — caught by `typingIntoHostedTaskFieldRendersSuggestions`),
  TASK-id0, TASK-idPlus1, STALE-cache, STALE-cacheClearTitle, NP-resolveReadFailOffers,
  CHAIN-dropAfterHop, AW3-flagAfterAwait, ADD-tryBang (check exit 1), TAP-idGate; after `47c8f66`,
  CANCEL-setIDOnly and CANCEL-idOrderSwap.
- `guard !Task.isCancelled` is after the only `await` and before both writes; `loadedForReloadID` is
  `@Observable`-tracked; `HoldingRecentNamesStore` cannot double-resume.
- Boundaries: `FocusCore/Sources` imports `Foundation` only; no production store write, logging,
  network or `UserDefaults` added; no line-number citation added.

## What was not independently reviewed

`47c8f66` (one test assertion, three doc comments) and this round's `sad.md` Flow H edit landed after the
three reviewers reported. They were verified by execution in the orchestrating session — both surviving
mutants RED at the new assertion, the full gate green — and not by a fourth clean-context pass. Their
content is exactly what the findings asked for; a round 22 over them is available if wanted.

## Resolution

All four findings resolved via `AskUserQuestion` (Andrii R, 2026-09-27): **R21-S1 closed by the user's
real-app run ("all as described")**; **R21-T1, R21-Q1, R21-Q2 fixed in `47c8f66`**. None deferred, none
dismissed. No open stage-1 finding remains.

## Gate

**PASS.** The artifact chain is intact for a twenty-first round; every AC is covered, clause by clause
for all 16 across rounds 19–21; the gate is green (vet exit 0; 89 / 63 / 515 tests, 610 cases; no
test-host restart) and stable; and the one behaviour no test window could show — the real popover
re-running the reload — has now been run against the app.

Ship next: `/clear`, then `/sdd:ship session-flow` — which, per `CLAUDE.md`, also writes the part report
(`part-report` skill) in the same pass as the changelog and the PR. Carry forward to that report: the
four deferred items above, notification delivery still unmeasured, the crash check never yet run on the
CI runner's Xcode, and the teardown-crash residual in `scripts/check-test-run.sh`.
