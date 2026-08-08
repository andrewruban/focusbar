# Tracker — session-persistence

> Status of every task in the epic. `implement` updates `done` as it commits each task.
> States: `todo` · `in_progress` · `blocked` · `review` · `done`.

| # | Task | Layer | Owner | Estimate | Blocked by | Status |
|---|---|---|---|---|---|---|
| T1 | Enable App Sandbox entitlement | wiring | Tech Lead | S | — | done |
| T2 | Scaffold FocusData + promote SchemaV1 | migration | Tech Lead | M | — | done |
| T3 | Spike: measure SwiftData write latency | infra | Tech Lead | S | T2 | done |
| T4 | SessionStoring port protocol | ports | Tech Lead | S | — | done |
| T5 | SessionStore (SwiftData impl) | infra | Tech Lead | L | T2, T3, T4 | done |
| T6 | Coordinator: transition-write path | app | Tech Lead | M | T4 | done |
| T7 | Coordinator: restore + damaged history | app | Tech Lead | L | T6, T5 | done |
| T8 | Coordinator: wake realignment | app | Tech Lead | M | T7 | done |
| T9 | Coordinator: cancel + exit flush | app | Tech Lead | M | T8 | done |
| T10 | Coordinator: write-failure counting | app | Tech Lead | M | T9 | done |
| T11 | Wire into composition root | wiring | Tech Lead | S | T10, T5 | done |
| T12 | UI: pending-notice banner | ui | Tech Lead | M | T11 | done |
| T13 | Restore-matrix + crash-injection suite | tests | Tech Lead | L | T11 | done |

**Total:** 13 tasks, ~7–8 person-days.

## Review round — 2026-08-05 (findings F01–F17)

Follow-up tasks from `_review/review-2026-08-05.md`. All 15 done; F18–F21 deferred to spec §8.

| Task | Finding | Status |
|---|---|---|
| R0 | gate hole — `make test` skipped the app suite | done |
| R1 | F01 — title bound enforced at input, not by dropping records | done |
| R2 | F07 — notice rides in the write it announces (ADR-0005) | done |
| R3 | F05 — a notice-only row is not a corrupt snapshot | done |
| R4 | F04 — unreadable snapshot reset; notice once per snapshot | done |
| R5 | F06 — wake never rolls a live session backwards | done |
| R6 | F03, F08 — AC-10 notice deliverable; read ≠ write failure | done |
| R7 | F02 — a non-durable store announces itself | done |
| R8 | F16, F17 — launch/exit lifecycle races closed | done |
| R9 | F09 — AC-03 pinned to a real relaunch round-trip | done |
| R10 | F10 — real crash injection, not SwiftData semantics | done |
| R11 | F11, F12 — AC-05 history clause, AC-02 sleep clause | done |
| R12 | F13 — popover notice delivery seam | done |
| R13 | F14 — the three unmeasured §6 budgets | done |
| R14 | F15 — AC-08 sandbox-container evidence | done |

## Review round 2 — 2026-08-05 (findings F22–F33)

Follow-up tasks from `_review/review-2026-08-05-round2.md`. All 12 findings fixed; none deferred.
Round 1 closed 15 of its 17 findings genuinely — F13 and F14 were half-done (→ F25, F26), and the
R-commits introduced three new stage-1 defects (F22, F23, F24).

| Task | Finding | Status |
|---|---|---|
| R15 | F29 — package gate made deterministic (`--no-parallel`; the lock alone did not work) | done |
| R16 | F22, F23, F24, F30 — restore/wake truthfulness + dead code | done |
| R17 | F25, F26 — the unfinished halves of F13 and F14, both mutation-verified | done |
| R18 | F27, F28, F31, F32, F33 — AC-08 container leak, sound evidence, test-quality | done |

## Review round 3 — 2026-08-05 (findings F34–F44)

Follow-up tasks from `_review/review-2026-08-05-round3.md`. All 11 findings fixed; none deferred.
Round 2's twelve findings all closed genuinely, but three of its fixes introduced new defects (F34,
F35) or shipped on a false premise (F37 — a file reported deleted that was not), and two comments
contradicted the code.

| Task | Finding | Status |
|---|---|---|
| R19 | F34, F41, F37, F38, F42 — launch wiring extracted + mutation-tested; test-probe narrowed; stress test really deleted; contradictory comments and stray files removed | done |
| R20 | F39, F35, F36 — restore/wake join the exit-drain chain; dismissal render assertion made real; relaunch tests reopen a real on-disk store | done |
| R21 | F40, F43, F44 — AC-08 guard covers `-wal`/`-shm`; script damage cleaned; race suite time-limited | done |

## Review round 4 — 2026-08-05 (findings F45–F53)

Follow-up tasks from `_review/review-2026-08-05-round4.md`. All 9 findings fixed; none deferred.
Round 3's eleven findings all closed genuinely; R19–R21 introduced no new functional defect. F45
was pre-existing across all four rounds — a silent total-loss path reachable by quitting shortly
after launch — found for the first time this round.

| Task | Finding | Status |
|---|---|---|
| R22 | F45, F47 — exit-during-restore data loss closed (two guards); `applicationShouldTerminate` extracted and tested | done |
| R23 | F46 — the AC-05 reset write joins the exit-drain chain too; `pendingWrite` comment corrected | done |
| R24 | F48–F53 — deterministic container release, AC-08 guard robustness, three comment/test-quality fixes | done |

## Review round 5 — 2026-08-05 (findings F54–F63)

Follow-up tasks from `_review/review-2026-08-05-round5.md`. All 10 findings fixed; none deferred.
Round 4's nine findings all closed genuinely; R22–R24 introduced four regressions (F55, F56, F58,
F59) — the first round since round 1 to introduce any. F54 was pre-existing, missed by all five
rounds: a second ghost-session path in the same launch-read window as F16 and F45.

| Task | Finding | Status |
|---|---|---|
| R25 | F54 — a cancel during restore's read no longer resurrects the cancelled session (AC-07) | done |
| R26 | F55, F56, F58, F59 — guard 1 made genuinely provable, the quit bounded against a stuck restore, sleep-and-hope removed, notification channel isolated | done |
| R27 | F57, F60–F63 — comment truthfulness (2 sites), test-double symmetry, one unified snapshot builder, stale spec §8 premise corrected | done |

## Review round 6 — 2026-08-06 (findings F64–F71)

Follow-up tasks from `_review/review-2026-08-06-round6.md`. All 8 findings fixed; none deferred.
Round 5's ten findings were 8 closed cleanly, 2 not genuinely closed (F54's subsumption claim,
F57's own citations). R25–R27 introduced two regressions (F65, F69) — rounds 2/3/5 each introduced
defects, round 4 introduced none, round 6 the smallest count yet (2, both test/logic-level, no new
AC-observable defect beyond the pre-existing ones round 6 itself found).

| Task | Finding | Status |
|---|---|---|
| R28 | F64, F65 — a wake now counts as live input, and drains any in-flight write before reading | done |
| R29 | F68 — the exit flush itself is bounded, not only the launch restore's read | done |
| R30 | F66, F67, F69–F71 — comments cite by function name only, a no-op test call fixed, test-double symmetry and cancellability closed | done |

## Review round 7 — 2026-08-06 (findings F72–F79)

Follow-up tasks from `_review/review-2026-08-06-round7.md`. All 8 findings fixed; none deferred.
Round 6's eight findings all closed genuinely, but R28 introduced a regression this round caught:
`DelayedSessionStoring`'s read-your-writes change silently defused the F16 and F54 regression tests
(verified directly — with `restore()`'s guard deleted, both kept passing). The two reviewers
dispatched this round directly contradicted each other on that exact question; a mutation settled it.

| Task | Finding | Status |
|---|---|---|
| R31 | F74 — read-your-writes gated behind an opt-in flag; guard-deletion mutation re-verified to fail F16+F54 again | done |
| R32 | F72, F73 — the drain loops until the chain tail stops moving; the wake-read window now has its own guard (`pendingWake`) | done |
| R33 | F75 — `CancellableLatch`'s lost-wakeup race closed with an `isCancelled` flag | done |
| R34 | F76–F79 — comment truth (already closed as a byproduct of R31), sleep-and-hope removed, the composite timeout documented, redundant `isIdle` dropped for `TimerStateCase` | done |

## Review round 8 — 2026-08-06 (findings F80–F87)

Follow-up tasks from `_review/review-2026-08-06-round8.md`. All 8 findings fixed; none deferred.
R32 introduced one new production defect (F80) one line from the fix that caught the same class,
plus two weak regression tests (F81, F83). Fixing F80 with a naive `pendingWrite != nil` write-check
introduced a genuine infinite-loop hang, self-caught before commit by running the suite and finding
the test host pinned at 99% CPU — fixed by tracking the drained tail exactly as the wake branch
already did. The new F80 test's first version also passed under its own mutation by luck of write
timing; fixed by making the wake's completion write slow too, removing that race.

| Task | Finding | Status |
|---|---|---|
| R35 | F80, F81, F82, F83, F84 — `flushBeforeExit` drains both chains until neither moves; `Task`'s real `Equatable` conformance replaces the generation counter; both regression tests sequence off an `onDrainBegan` hook instead of a sleep; stale doc citations corrected | done |
| R36 | F85 — the wake's read window gets its own live-input guard (`liveInputGeneration`), mirroring `restore()`'s | done |
| R37 | F86 — `readsOwnWrites` renamed `samplesRowAtCompletion` with an explicit selection rule | done |
| R38 | F87 — `.claude/settings.local.json` added to `.gitignore` | done |

## Review round 9 — 2026-08-06 (findings F88–F91, F100–F106)

Follow-up tasks from `_review/review-2026-08-06-round9.md`. All 11 findings fixed; none deferred.
F100 was the round's most consequential: R35's fix for F80 left the identical defect shape one
statement later — `flushBeforeExit`'s own final write (after the drain) had no guard against a wake
starting during it. Closed by looping the whole drain-then-write until a full pass sees neither
chain move during the write, not just draining once up front. F91/F103 were a matched pair on
`liveInputGeneration`: it counted routine ticks as live input (over-counting, silently skipping
wake's own write) while never counting a wake's own controlled reconcile (under-counting, silently
dropping the AC-01 confirmation on a launch-restore race) — fixed together since both are the same
bump-site design question. Two regression tests were themselves unreliable on re-verification
(F88, measured ~1 run in 20; F102 never exercised the case its own guard's doc claimed to cover) and
were redesigned, then mutation-verified 5/5.

| Task | Finding | Status |
|---|---|---|
| R39 | F100 — `flushBeforeExit` loops guard→write→redrain until neither chain moves during its own final write; mutation-verified 5/5 | done |
| R40 | F91, F103, F101 — `liveInputGeneration` bumped only for owed writes (not routine ticks); `restore()` queues the AC-01 confirmation when a racing wake, not this call, applied the resume; redundant `hasSeenLiveInput` deleted | done |
| R41 | F88, F89 — F72's regression test redesigned around `endFocus()` (one completion write, no intermediate plain-snapshot write to race for a delay slot) plus an unconditional, counter-independent `recordDelay`; comment corrected to the real write sequence; mutation-verified 5/5 | done |
| R42 | F90, F105 — F73's regression test now asserts `savedSnapshots.count` grew, not state alone; its comment corrected to cite the reconcile, not the write landing, as what satisfies the guard | done |
| R43 | F102 — added the discriminating case F85's guard doc claimed to cover (a session already running, cancelled during the wake's read) instead of only the idle-start case; mutation-verified 3/3 | done |
| R44 | F104, F106 — `pendingWrite`'s doc corrected (the chain is drained, never emptied; the write COULD chain, it simply doesn't); `onDrainBegan` marked `@ObservationIgnored` to match `SessionController.onStateChange`'s precedent | done |

## Review round 10 — 2026-08-06 (findings F110–F113, F120–F126)

Follow-up tasks from `_review/review-2026-08-06-round10.md`. Eight findings fixed, one dismissed
with reason. F112 was the round's most consequential: it exposed the ROOT CAUSE behind six rounds of
findings on one variable (F54, F64, F85, F91, F103, F112). `liveInputGeneration` was being asked two
different questions — "was a write owed?" (wake's question; a case-crossing tick owes one) and "did
the Engineer act?" (restore's question; a tick is not the Engineer) — and every prior round had
re-tuned the single bump site instead of splitting the signal. Split into `owedWriteGeneration` and
`userCommandGeneration`, with the origin (`.command` | `.timer`) now carried on
`SessionController.onStateChange`.

F113/F124 is the round's only **dismissed** finding, and both reviewers raised it independently:
they read the new banner branch as announcing a resume for an incompatible-version snapshot AC-05
says must be reset. Unreachable — `Transitions.isValid` gates on `schemaVersion`, so `reconcile`
resets the engine to `.idle` for such a row, the branch is never taken, and the normal path queues
`.unrestorableState` correctly. "Incompatible version but engine-valid" is not a reachable state.
The comment that misled both reviewers (asserting the version check was skipped there) is corrected.

Two regression tests were again unreliable on re-verification — the round's recurring lesson. F110
was the third round on one assertion (F83 → F105 → F110): its baseline was sampled before the wake's
own write, so the wake alone satisfied it. F120 found that F100's fix has two halves and only the
re-drain was ever exercised; the re-issue — the only defence when flush's stale write lands LAST,
which is reachable because that write is off-chain against an actor store — was pinned by nothing.

| Task | Finding | Status |
|---|---|---|
| R45 | F112 — live-input counter split into `owedWriteGeneration` (wake's question) and `userCommandGeneration` (restore's question); `StateChangeOrigin` added to the `onStateChange` seam so a timer tick is no longer read as Engineer action. F113/F124 dismissed as unreachable; the comment that caused it corrected | done |
| R46 | F110 — F90's assertion counted absolutely (`>= 2`: the wake's write AND flush's own) instead of against a baseline the wake itself moved; mutation-verified | done |
| R47 | F120 — added the inverted-timing case where flush's own write is the slow one, so only the re-issue keeps the stale row from landing last; mutation-verified, and the only test of 150 that catches a re-issue-only mutation | done |
| R48 | F121, F111, F123 — false loop-termination argument replaced with the real two-part bound (finite chain-moving events + `terminateFlushTimeout`'s abandon); the stale "drains only `pendingWrite`" claim F104 missed in `FocusBarApp`; the F80 test's `slowWrites: 2` note re-argued from order-independence | done |
| R49 | F122, F125 — unexercised `atLeast:` threshold reverted to a one-shot flag; `onDrainBegan`'s one-shot consumers hardened against the repeat fire F100's loop made possible, and its doc corrected to "once per drain" | done |
| R50 | F126 — guard 2 hoisted out of the loop where it could never fire after the first pass, while keeping the drain on the return path (the finding's literal suggestion would have abandoned in-flight writes) | done |

## Review round 11 — 2026-08-07 (findings F127–F133)

Follow-up tasks from `_review/review-2026-08-06-round11.md`. All seven findings fixed; one
(F133) turned out moot. F128 was the round's most consequential: it eliminated an entire class of
races — F54, F64, F85, F91, F103, F112 had each re-tuned how `restore()` and a racing wake
recognize each other's effects, but F128 found a case (an incompatible-version snapshot) where a
racing wake could destroy the evidence `restore()` needed before ever detecting the race at all.
The fix is structural rather than another bump-site tweak: `performWakeRealignment` now refuses to
run at all until `hasCompletedRestore` is true, which makes F64/F103/F112's whole "wake settles
before a late restore" scenario unreachable by construction — their regression tests were retired
and replaced by one that pins the new invariant directly (an early wake is inert; `restore()` alone
reconciles and confirms). Every other wake-exercising test in the suite needed a preceding
fresh-install `restore()` call to remain reachable at all, and the read-handshake test double
gained a counted `atLeast:` threshold so a test can still synchronize on the wake's own read once
restore's read is no longer the first one issued.

| Task | Finding | Status |
|---|---|---|
| R51 | F127 — `restore()`'s live-input early return now previews what `reconcile` would emit for the just-read snapshot (via `TimerEngine.previewReconcile`, a scratch-copy reconcile that never touches live state) and records any completed focus it finds, before giving up on the snapshot — closing a silent, permanent loss of an AC-04 completion when an Engineer command raced the read | done |
| R52 | F128 — `performWakeRealignment` gated on `hasCompletedRestore`; closes the AC-05 hole where a racing wake could reconcile-and-silently-overwrite an incompatible-version row before `restore()`'s own read ever saw it. Structurally retires F64/F103/F112's "wake before restore" scenario; their tests replaced by one pinning the new invariant. Every other wake test updated to run a fresh-install `restore()` first; the read handshake gained `atLeast:` to target the right read | done |
| R53 | F129 — added the discriminating case-crossing-tick-during-wake-read test the round's own review specified; mutation-verified (temporarily reverted the counter split, confirmed only this new test fails, reverted back) | done |
| R54 | F130, F131, F132 — corrected the F123 comment's order-independence argument to the real suspension-point reason; named `autoStartEnabled: false` as F121's point-1 premise; applied `@ObservationIgnored` to the coordinator's remaining six non-UI stored properties for consistency with `onDrainBegan`. F133 dismissed as moot — its target function was retired by R52's restructuring, not renamed | done |

## Review round 12 — 2026-08-07 (findings F134–F136, F140–F142)

Follow-up tasks from `_review/review-2026-08-07-round12.md`. F127–F131 and F133 confirmed CLOSED;
F132 PARTIAL (its fix closed the round-11-enumerated list, not the underlying rationale — 4 more
properties meet the same criterion). All 13 ACs trace end-to-end; AC-04 and AC-05, downgraded to
PARTIAL in round 11, are restored to SATISFIED. No stage-1 (AC-blocking) finding survived this
round — all six are stage-2 hygiene/test-adequacy, same disposition as every prior round (fix now).

| Task | Finding | Status |
|---|---|---|
| R55 | F134 — deleted the `restore()` branch F128's `hasCompletedRestore` guard made unreachable; left a comment pointing at F128 instead of the stale one | done |
| R56 | F135 — annotated the 4 additional non-UI stored properties `@ObservationIgnored` (`consecutiveFailures`, `lastAttemptedSnapshot`, `undurableNotices`, `hasCompletedRestore`), verified via grep that no view reads any of them | done |
| R57 | F136 — added an assertion on the persisted `store.savedSnapshots.last` (title) to F127's regression test; mutation-verified (`advancingTo: advanced` → `:snapshot` failed exactly this assertion, reverted) | done |
| R58 | F140 — named `previewReconcile` as a narrow, behavior-preserving exception in `sad.md`'s frozen-boundary list and added it to timer-core's `public-api.md` + `api-sync-report.md` (F6) | done |
| R59 | F141 — dropped the stale `(:534)` line-number citation in the F130 comment, function-name citation only, per the file's own stated convention | done |
| R60 | F142 — `wakeBeforeRestoreCompletesIsInertRestoreConfirmsAlone` now seeds a reconcilable snapshot BEFORE the early wake, making `hasCompletedRestore` the only thing stopping it; mutation-verified (`guard hasCompletedRestore || true` failed exactly this test, reverted) | done |

## Review round 13 — 2026-08-08 (findings F143–F147)

Follow-up tasks from `_review/review-2026-08-08-round13.md`. F134, F136, F140, F142 confirmed
CLOSED; F135 and F141 PARTIAL — both round-12 fixes closed the specific instance cited without
closing the underlying pattern, which is why F135 (a `@ObservationIgnored` completeness gap) has
now recurred three times (F132 → F135 → F145) and F141 (a comment-truth fix) shipped a fresh
stale citation in the very same sentence that fixed the last one. All 13 ACs trace end-to-end; no
AC regressed. No stage-1 (AC-blocking) finding survived this round — all five are stage-2
hygiene, same disposition as every prior round (fix now).

| Task | Finding | Status |
|---|---|---|
| R61 | F143 — replaced all three stale citations with symbol names (`performWakeRealignment`'s guard, `restore()`'s own `defer`, `pendingWrite`'s doc comment) | done |
| R62 | F144 — rewrote `SessionPersistenceCoordinator.swift`'s pre-branch comment to describe only the surviving counter-only check, folding the F128 unreachability argument in rather than leaving the deleted disjunction's rationale standing | done |
| R63 | F145 — annotated `controller` and `SessionController.engine` `@ObservationIgnored`; replaced every per-property "round N, FNNN" citation and the miscounted "seven" count with one stated rule ("`@ObservationIgnored` unless a view reads it directly") that doesn't need recounting | done |
| R64 | F146 — F134's removal comment now states its precondition explicitly: the invariant holds because `AppComposition` issues exactly one `restore()` per coordinator, and a second call would reopen the window | done |
| R65 | F147 — bumped `updated_at` in `timer-core/contracts/public-api.md` and `api-sync-report.md` to 2026-08-08, the date `previewReconcile`/row F6 were actually added | done |

## Review round 14 — 2026-08-08 (findings F148–F153)

Follow-up tasks from `_review/review-2026-08-08-round14.md`. F143, F144, F146, F147 confirmed
CLOSED; F145 PARTIAL a fourth time (annotations closed, rule wording still wrong). All 13 ACs
trace end-to-end; no AC regressed. No stage-1 (AC-blocking) finding survived this round — all six
are stage-2, same disposition as every prior round (fix now), except this round also breaks the
seven-consecutive-round comment-truth-recurrence pattern both reviewers flagged: F148 gets a
structural fix (a guard) instead of a sixth comment patch, and `restore()`'s ~65-line rationale
block is trimmed rather than rewritten again.

| Task | Finding | Status |
|---|---|---|
| R66 | F148/F149 — added `guard !hasCompletedRestore else { return }` at the top of `restore()`, enforcing the once-per-coordinator precondition instead of only documenting it; resolves F149's stale unqualified claim as a side effect (mutation-verified: reverting the guard reintroduces the failure the new regression test `restoreCalledTwiceDoesNotReopenTheIdleClobberWindow` catches) | done |
| R67 | F150 — rewrote `restore()`'s pre-branch rationale to cite the true reason a tick can't trip the counter branch (`origin == .timer` excluded from the bump) instead of an idle-ness non sequitur, and dropped the false "exactly what it should do" fall-through claim; also trimmed the block from ~24 lines to ~12 | done |
| R68 | F151 — `@ObservationIgnored` rule now says "every **mutable** stored property" (excluding `let` properties like `store`/`tickInterval` from the rule's literal scope) and names each type's own view-read exemption (`pendingNotice` here, `state` in `SessionController`) instead of one shared example | done |
| R69 | F152 — `hasCompletedRestore`'s doc now qualifies "`pendingWrite` is nil for the whole of the read" with its real exception (`attach`'s closure can chain a write mid-read if the Engineer acts), instead of stating an unconditional premise `attach`'s own closure contradicts | done |
| R70 | trim — `restore()`'s post-branch dead-code comment cut from 11 lines re-litigating three rounds of history to 6 lines stating the current, single true reason (F148's guard) | done |
| R71 | F153 — restored `api-sync-report.md`'s `last_reconcile` to its true prior value; the F6/`previewReconcile` edit stays recorded in the findings table, not in a field that implies a reconcile check ran | done |

## Review round 15 — 2026-08-08 (findings F154–F155)

Follow-up tasks from `_review/review-2026-08-08-round15.md`. F148–F153 confirmed CLOSED (F148
mutation-verified against the round-14 regression test). No stage-1 (AC-blocking) finding; both
findings stage-2, same disposition as every prior round (fix now). Both reviewer subagent
dispatches for round 15 failed on an account spend limit before producing a report; the trace was
completed directly against the source instead (see the round-15 record's Reviewers row).

| Task | Finding | Status |
|---|---|---|
| R72 | F154 — `restore()`'s pre-branch rationale (`:369-377`) cited the wrong guard for wake-inertness: F148's `hasCompletedRestore` guard (top of `restore()`) only blocks a *second* call, and was credited with protecting the *first* call's read window — a protection `performWakeRealignment`'s own, pre-existing guard (round 11, F128) already provided three rounds earlier. Corrected the citation to name F128's guard explicitly as distinct from F148's. While trimming this block, found and fixed the identical misattribution one paragraph below (`:410-416`, the dead-branch note): it credited F148 for why the removed branch was already dead in round 12 (F134), when F128 alone was the reason at that time — F148 only additionally closes the *second-call* reopening round 13 (F146) found. Split the note into both facts, correctly dated. Not raised as a separate finding in the round-15 record since it surfaced during the F154 fix itself, in the same block the resolution asked to trim further | done |
| R73 | F155 — `restoreCalledTwiceDoesNotReopenTheIdleClobberWindow`'s state assertion didn't independently discriminate a guard removal (the clock never advanced between the wake and the second `restore()` call, so an un-guarded reconcile of the same stale stub against the same current time coincidentally reproduced the same 1200s value). Advanced the clock by 60s before the second call, so an un-guarded reconcile would now compute `.seconds(1140)` instead — both assertions in the test now genuinely discriminate | done |

## Review round 16 — 2026-08-08 (findings F156–F157)

Follow-up tasks from `_review/review-2026-08-08-round16.md`. No stage-1 (AC-blocking) finding; all
13 ACs and all six user stories re-traced end-to-end with no regression. Both findings stage-2,
same disposition as every prior round (fix now).

| Task | Finding | Status |
|---|---|---|
| R74 | F156 — the dead-branch note at `:406-413` (rewritten by round 15's own F154 fix) asserted "no caller can reach this point except exactly once", false for two *overlapping* `restore()` calls: `hasCompletedRestore` is set by `defer` on return, not on entry, so both calls pass the top-of-function guard before either returns. No production call site issues a concurrent `restore()`, but the claim was an absolute invariant a future maintainer could build on — the ninth consecutive round in which a comment-truth fix shipped a fresh comment-truth defect, and the first empirically disproven. Rather than rewrite the block a fifth time, deleted it outright: it documented a branch removed in round 12 (F134), and the live precondition it kept trying to restate is already carried, enforced, at the guard itself (`:354-358`) | done |
| R75 | F157 — `restoreCalledTwiceDoesNotReopenTheIdleClobberWindow` used the default 1s `tickInterval`, so after round 15's F155 clock advance, a stray real-time tick firing before the second `restore()` call's assertions could independently produce the same `.seconds(1140)` the assertion message attributes to a missing guard — a wall-clock-dependent flake with a misleading diagnosis under load. Set `tickInterval: .seconds(3600)`, the precedent already used for this exact reason in `caseCrossingTickDuringWakeReadSuppressesReconcile` (`:976`) | done |

## Review round 17 — 2026-08-08 (finding F158)

Follow-up task from `_review/review-2026-08-08-round17.md`. No stage-1 (AC-blocking) finding; both
round-16 findings (F156, F157) confirmed CLOSED (F157 mutation-verified: with `restore()`'s guard
deleted, the affected test fails at both assertions with the predicted values). One stage-2
finding, disposed the same way as every prior round (fix now).

| Task | Finding | Status |
|---|---|---|
| R76 | F158 — the `caseCrossingTickDuringWakeReadSuppressesReconcile` precedent comment added by R75 cited a line number (`:976`) that the same commit's own 4-line insertion shifted out from under before the commit landed — `:976` ended up pointing at the last line of that test's doc comment, not the `tickInterval` construct it meant. Violates the convention `SessionPersistenceCoordinator.swift:78-81` states explicitly (adopted after F57, F66): cite by function name only, never a line number, because a line number in a comment shifts on every edit to the comment itself. Deleted the `, :976` fragment; the function name is correct and greppable on its own | done |

## Review round 18 — 2026-08-08 (findings F159–F161)

Follow-up tasks from `_review/review-2026-08-08-round18.md`. No stage-1 (AC-blocking) finding; all
13 ACs and all six user stories re-traced end-to-end with no regression, and round-17's F158
confirmed CLOSED at source. Three stage-2 findings, all comment-only, all disposed fix-now.

| Task | Finding | Status |
|---|---|---|
| R77 | F160 — `AppLifecycleObserver.swift:4`'s class doc claimed "Sleep/wake here (T8); launch/terminate added by T9/T11", false in both halves: the type registers only `NSWorkspace.didWakeNotification` (no sleep hook exists anywhere in the app), and launch/terminate were never added to this file — they shipped in `AppComposition.wirePersistence` / `AppComposition.terminate`; the file's whole history on this branch is T8 plus one round-4 test fix. Rewrote the doc to state the shipped split, citing by symbol name per the `SessionPersistenceCoordinator.swift:78-81` convention | done |
| R78 | F159 — a class-sweep after F158 found two more line-number citations of the same shape: `PopoverNoticeSeamTests.swift:8` cited `test-plan.md:21`, `RestoreLatencyTests.swift:9` cited `test-plan.md:73-75`. Both were accurate today but drift-prone. Re-cited by section heading (`test-plan.md`'s "## Levels" table / "## NFR validation (load)") instead of line number | done |
| R79 | F161 — `RestoreLatencyTests.swift`'s doc quoted the full launch-to-first-render §6 scenario, but the timed window opens after `makeTestContainer` and the 1000-record seed, excluding the `ModelContainer` open the real launch path pays. Fixed the doc, not the test: stated the actually-measured scope (`restore()` against an already-open store) and pointed at the existing `spec.md` §8 (F18) tracking item for the excluded launch-time cost | done |

## Review round 19 — 2026-08-08 (findings F162–F167)

Follow-up tasks from `_review/review-2026-08-08-round19.md`. No stage-1 (AC-blocking) finding; all
13 ACs and all six user stories re-traced end-to-end from `spec.md` (counts re-derived, not carried
forward) with no regression. Round-17/18's F158, F159, F160 confirmed CLOSED at source; F161's test
is correct and only the pointer its fix introduced was wrong. Six stage-2 findings, all disposed
fix-now. One executable change (R85); the rest are comment and SDD-doc text.

| Task | Finding | Status |
|---|---|---|
| R80 | F162 — `flushBeforeExit`'s doc carried three false claims: it attributed the `applicationShouldTerminate` hook to `AppLifecycleObserver` (the *exact* claim round 18's F160 fix deleted from that file — the sweep grepped the behavioural signature `willSleep`/`didWake`, so it missed the same proposition phrased as ownership one file over); it said the call "does not let the process exit until it returns", which `awaitWithTimeout` contradicts by abandoning the loser at `terminateFlushTimeout` — a bound this same function's own point 2 states correctly ~40 lines below and `CompositionPersistenceTests` pins; and it cited "flow 4", which is `sad.md`'s cancellation flow, not durability-at-exit (`sad.md` §8). Rewrote all three, citing by symbol per the `SessionPersistenceCoordinator.swift` convention, and noted explicitly that the `sad.md` §5/§8 hook assignment is the deferred `spec.md` §8 question rather than a description of what ships | done |
| R81 | F163 — round 18's F161 fix routed the excluded container-open cost to `spec.md` §8's F18 item, which tracks a *different* cost: the whole-history `loadHistory` decode, which runs inside `restore()` via `checkHistoryForDamage` and is therefore inside the timed window and measured. Closing F18 would have silently taken the pointer with it. Stated the container-open gap as unmeasured **and untracked** in place, and spelled out the distinction from F18 | done |
| R82 | F164 — `data-model.md` and `test-plan.md` both named `makeStoredLiveSnapshot(...)` / `makeStoredFocusSession(...)` as the seed strategy; a repo-wide grep returns zero Swift hits for either — the shipped builders are `makeSnapshot` / `makeFocusSession` (domain values; the store does the row encoding) plus `makeCorruptSnapshotData()`. Replaced both bullets and the test-plan seed line with what ships, and made the domain-not-row distinction explicit so the phantom row-builders are not re-invented | done |
| R83 | F165 — `data-model.md`'s container bullet claimed "every `FocusData` test uses [in-memory], never the real on-disk container, per this document's own note that package tests must not write real files during a run": false twice over — `StorageBudgetTests` deliberately uses the on-disk `makeStoreContainer(at:)` because storage growth and write latency are meaningless in memory, and the document contains no such note. Documented the real two-factory split and the actual rule (temp directory, torn down with the test) | done |
| R84 | F166 — `restoringTwiceDoesNotDuplicate` was named and documented for restore-level dedupe but never called `restore()`; its body drives `SessionStore` directly and proves the `@Attribute(.unique) id` upsert. Renamed to `duplicateRecordCollapsesOnUniqueID` with a title naming the backstop, corrected the assertion message ("however often it is offered to the store"), and pointed the AC-06 comment at `repeatedWakesDoNotDuplicate` + the `SessionPersistenceLifecycleRaceTests` second-`restore()` case, which do carry the end-to-end property | done |
| R85 | F167 — round 18's "flake sweep, cleared" was over-broad. `cancelThenRelaunchReadsIdleBack` (AC-07) gated its row fetch and relaunch assertion on a bare 20 ms sleep after `cancel()`, whose write is issued by `attach`'s chained Task that nothing awaits — under the 32-suite parallel run a slow host reads the stale `.focus` row and reports "a stale session resurrected", a false red against correct code. Replaced both sleeps with `await coordinator1.flushBeforeExit()`, the deterministic drain the same file already uses in the test below it. Verified non-trivial by mutation: with `controller1.cancel()` removed the test fails with `got .focus(remaining: 1500.0 seconds) — a stale session resurrected`, which also proves the focus write lands before the drain, so the focus→idle overwrite the test is named for is still genuinely exercised — now guaranteed by the chained drain rather than by timing. The AC-10 write-failure counter sleeps were left alone by the user's disposition (they have not flaked; the churn is not earned), and this record no longer asserts the class is swept | done |

## Review round 20 — 2026-08-08 (findings F168–F170)

Follow-up tasks from `_review/review-2026-08-08-round20.md`. One stage-1 (AC-blocking) finding —
the first this feature has produced since round 10 — plus two stage-2. All 13 ACs and all six user
stories re-traced end-to-end from `spec.md` with no regression once F168 is fixed.

| Task | Finding | Status |
|---|---|---|
| R86 | F168 — round 19's F167 fix replaced a flaky sleep with `flushBeforeExit()`, which killed the flake but silently cost AC-07 its discrimination: `flushBeforeExit` drains **and then writes** `controller.snapshot()` itself past its own guard (cleared by the earlier start write's `lastAttemptedSnapshot`), so the idle row `cancelThenRelaunchReadsIdleBack` read was the flush's write, not the cancel's — mutation-proven both directions (with the transition path's idle write disabled, the test passed; the pre-round-19 sleep-based version of the same file, under the identical mutation, failed). Fixed by draining without writing: `drainPendingOperations()` (`SessionPersistenceCoordinator.swift`) is now `internal` rather than `private`, its own doc explaining why (a test needs to isolate a transition's own write from `flushBeforeExit`'s follow-up write). The test now calls it in place of `flushBeforeExit()` and asserts `store.loadLiveSnapshot()` reads `.idle` immediately after the drain, before the relaunch. Re-verified by mutation on the repaired test: the same mutation now fails at the new assertion (`rows.count → 0`, "expected the cancel to persist idle by itself, got nil"); the unmutated source passes. **Superseded by R89/F171**: this row's "re-verified by mutation" was against a mutation that disabled every idle write, including the start's — a second manufacturer (`start()`'s own deferred write, which lands as idle rather than `.focus` when undrained) went unnoticed and kept the test green under a mutation scoped to the cancel alone. See R89 | done |
| R87 | F169 — the F165 replacement rule ("torn down with the test") was false: `StorageBudgetTests` deliberately leaves its on-disk temp directory in place, because SwiftData keeps writing through a background queue after the last `await` returns and tearing the file out from under a live `ModelContainer` is its own hazard. `test-plan.md:61` and `:62` also contradicted each other one line apart (an on-disk exception, then "each test constructs its own in-memory container"). Rewrote `data-model.md`'s container-factory bullet to state the real rule and dropped the unbacked "durability across a reopen" use case (no test reopens a container); aligned `test-plan.md`'s cleanup-boundary line with the exception its own preceding line states | done |
| R88 | F170 — the F166 replacement comment cited `SessionPersistenceLifecycleRaceTests`'s second-`restore()` case as a second AC-06 end-to-end pin; it isn't one — that test drives a test double, completes no focus, and never reads history, so it pins F148's second-call no-op guard, not AC-06's exactly-once property. Removed it from the AC-06 comment in `SessionPersistenceRestoreMatrixTests.swift`, leaving `repeatedWakesDoNotDuplicate` (`SessionPersistenceHistoryAndSleepTests`) as the sole, genuine end-to-end pin, and noted what the removed pointer actually covers so it isn't re-added by a future sweep | done |

Gate green: `make vet` + `make test`, 86 + 24 unit/integration, app suite green (`** TEST SUCCEEDED **`).

## Review round 21 — 2026-08-08 (findings F171–F176)

Follow-up tasks from `_review/review-2026-08-08-round21.md`. One stage-1 (AC-blocking) finding — a
re-raise of F168, closed in letter but not in substance — plus five stage-2, four of them new false
statements introduced by `82efd23`'s own replacement prose. All 13 ACs and all six user stories
re-traced end-to-end from `spec.md` with no regression once F171 is fixed.

| Task | Finding | Status |
|---|---|---|
| R89 | F171 — round 20's F168 fix removed `flushBeforeExit` as a manufacturer of AC-07's asserted idle row, but a second manufacturer was never identified: `start()` and `cancel()` run back-to-back with no suspension point, so the start's chained write does not execute until the drain — and `performTransitionWrite` stamps `controller.snapshot()` **live**, by which time the engine is already idle. The transition path wrote idle twice and `.focus` never, so the row the test read was not an overwrite of anything; mutation-proven independently by both the reviewer and the dispatcher (with the cancellation's write enqueue removed alone, all 153 app tests in 32 suites passed). Fixed by draining and asserting `.focus` **between** `start()` and `cancel()`, so the row genuinely goes focus→idle and only the cancel can produce the idle row. Re-verified by mutation scoped to the cancellation's write alone (both generation counters left intact): the repaired test fails at the `.idle` assertion (`"expected the cancel to persist idle by itself"`, which reports `got .focus(remaining: 1500.0 seconds)` — the row genuinely holds the start's write) and at the relaunch assertion (`"expected idle after relaunch"`, `"a stale session resurrected"`); the unmutated source passes. **The new intermediate `.focus` assertion passes under that mutation, by design** — it is a precondition guard that forecloses a vacuous pass on an empty row, not the element that kills the mutation; the isolator is the drain that precedes it (review round 22, F177). Cited by assertion message rather than line number, per R91's own rule (review round 22, F178) | done |
| R90 | F172 — the F168 doc comment claimed `performWakeRealignment` is a safe production caller of `drainPendingOperations()`, contradicting the paragraph four lines above stating that call deadlocks. Corrected to name `flushBeforeExit` as the only production caller | done |
| R91 | F173 — three stale line-number citations introduced by `82efd23` itself, in a file whose own convention forbids them: `:683` (now `:690`) for `flushBeforeExit`'s guard, `:154` (now `:161`) for `drainPendingOperations` in `tracker.md`, and a "point 2" reference in `SessionPersistenceCancelExitTests.swift` that named the wrong paragraph. All replaced with symbol/name citations | done |
| R92 | F174 — `test-plan.md:81`'s per-record-growth scenario still claimed to run "into the in-memory store"; the only growth test is on-disk (`StorageBudgetTests`). Corrected, and dropped the leftover "durability across a reopen" clause from `Builders.swift:15` that F169's data-model.md fix had already removed elsewhere | done |
| R93 | F175 — "the builders are the single construction point" was false: `ScaffoldSmokeTests` and `WriteLatencyBenchmarkTests` construct `ModelContainer` inline, bypassing `makeContainer` and its lock. Qualified the claim in both `Builders.swift` and `data-model.md` to name the two stray construction sites | done |
| R94 | F176 — the F170 replacement comment still claimed AC-06's property is pinned "through a restore" by `repeatedWakesDoNotDuplicate`; that test's `restore()` call is a fresh-install no-op and the dedupe it proves happens across two `realignAfterWake()` calls. Corrected the comment to name the wake path, not a restore-path pin that does not exist | done |

Gate green: `make vet` + `make test`, 86 + 24 unit/integration; dedicated run of the touched suite
(`SessionPersistenceCancelExitTests`) `** TEST SUCCEEDED **`, 2 tests in 1 suite.
