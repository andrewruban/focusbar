# Review (round 10) — session-persistence — 2026-08-06

**Verdict: CHANGES REQUESTED**

| | |
|---|---|
| Scope | `git diff 6d5870e..HEAD` on `sdd/session-persistence` — 60 commits, since round 9 adds `39a2676` (claims F88–F91, F100–F106 closed) |
| Reviewers | two clean-context `sdd:reviewer` passes (opus, effort high): stage-1 whole-AC-set trace + round-9 closure re-verification; stage-2 concurrency/comment-truth/test-adequacy |
| Baseline read | `spec.md`, `sad.md`, `data-model.md`, `test-plan.md`, `tasks.json`, `adr/0001`–`0005`, `CONTEXT.md`, review records rounds 6–9, `SessionPersistenceCoordinator.swift`, `SessionController.swift`, `FocusBarApp.swift`, `AppLifecycleObserver.swift`, `SessionStore.swift`, all 14 cases of `SessionPersistenceLifecycleRaceTests.swift` |
| Gate | `make vet` clean; `make test` green (24 package tests + full app suite); `SessionPersistenceLifecycleRaceTests` run **12/12 consecutive** with no failure (round-9's ≈1-in-20 false pass, F88, is no longer reproducible) |

## Round-9 closure verdicts

| # | Verdict | Note |
|---|---|---|
| F88 | **CLOSED** | Test redesigned around `endFocus()` (single chained completion write) + unconditional `recordDelay` independent of `slowWrites`' shared counter. No resume-order tie-break survives; 12/12 reruns confirm. |
| F89 | **CLOSED** | Comment now states the actual 2-write sequence; `recordDelay` is load-bearing. |
| F90 | **PARTIAL → F110** | Count assertion added, but its baseline is sampled while the wake's read is still in flight — the wake's own write alone can move the count and the assertion still passes with flush's own write deleted. |
| F91 | **CLOSED** (residual → F112) | Bump moved below the owed-write guard; no genuine Engineer action fails to bump. |
| F100 | **CLOSED** (residual → F120) | Guard→write→redrain loop genuinely closes the window: no suspension point between the post-write comparison and `return`; externally bounded by `terminateFlushTimeout` (5s); AC-06b ordering preserved. The *reissue* half (superseding a write that lands stale) is real but untested — F120. |
| F101 | **CLOSED** | `hasSeenLiveInput` deleted; no orphans; behavioural equivalence confirmed. |
| F102 | **CLOSED** | New test starts from a running session cancelled during the wake's read — the discriminating case; fails with the guard removed. |
| F103 | **CLOSED for its reported shape** (residuals → F112, F113) | `.restoreBanner` now queued non-tautologically; wake path verified silent (AC-02 "no confirmation" holds). |
| F104 | **CLOSED as cited** (new instance → F111) | `SessionPersistenceCoordinator.swift:67-77` corrected. Identical stale claim survives at `FocusBarApp.swift:151` — F111. |
| F105 | **CLOSED** | Comment now cites the reconcile, matching the code. |
| F106 | **CLOSED** | `@ObservationIgnored` present, matches `SessionController.swift:29`. |

## Findings

### Stage 1 — AC-relevant

- **[F110]** F90's regression test still cannot distinguish "flush wrote" from "flush wrote nothing": `countBeforeFlush` (`SessionPersistenceLifecycleRaceTests.swift:637`) is sampled while the wake's read is still in flight, before the wake's own chained write lands *inside* `flushBeforeExit`'s drain. That write alone moves the count 0→1, so `count > countBeforeFlush` (`:640`) and the state assertion (`:661`) both pass even with flush's own write (`SessionPersistenceCoordinator.swift:566-573`) deleted entirely. Third round in a row this test's premise has been narrated rather than pinned (F83 → F105 → F110). AC-02. **Independently confirmed** by the dispatcher: read the test, confirmed `countBeforeFlush` is captured immediately after `waitUntilLoadBegins()`, before the wake's write is issued.
- **[F112]** `liveInputGeneration`'s bump guard (`isTransition || session != nil`, `SessionPersistenceCoordinator.swift:236-243`) is satisfied by a case-crossing tick (e.g. `.focus`→`.overtime`), which is not genuine Engineer input — contradicting the guard's own doc ("genuine live input... never a routine same-case tick," `:239-241`, and `restore()`'s "the Engineer already acted," `:191`). Consequence: if F103's race (a wake reconciling during a launch `restore()`'s ≤500ms read) coincides with a boundary-crossing tick landing in that same window, `restore()`'s `> 0` branch (`:320-324`) takes over and returns with no `.restoreBanner` — a narrower recurrence of F103, uncovered by any test. AC-01, AC-02.
- **[F113 / F124]** Found independently by both reviewers. `performWakeRealignment` (`SessionPersistenceCoordinator.swift:478-527`) does not replicate `restore()`'s `schemaVersion` check (`:349`). If a racing wake reconciles an incompatible-version retained row before a launch `restore()`'s read completes, the engine is left non-idle and `restore()`'s new branch (`:325-340`) queues `.restoreBanner` ("Resumed your session") instead of `.unrestorableState` — announcing success for exactly the input AC-05 requires be reset with a notice. Disclosed candidly in a comment (`:333-335`) but recorded nowhere (no spec §8 entry, no prior review record). AC-05, AC-01.

### Stage 2 — concurrency, comment truth, test adequacy

- **[F120]** The *reissue* half of F100's fix — the part that actually supersedes a stale write when it lands after a wake's fresh write — is pinned by no test. `flushDrainsAWriteChainedDuringItsOwnDrain`'s timing (`writeDelay: 100ms`, wake's write `50→150ms`) only ever exercises the case where the wake's write lands last anyway (fixed by the re-drain alone); deleting the reissue (`SessionPersistenceCoordinator.swift:566-575`) still passes. Real defect shape F100 named: flush's own write is off-chain against an `actor`-isolated store, so two concurrent writes' landing order is undefined — only the reissue defends against flush's stale write landing *after* the wake's fresh one. AC-02.
- **[F121]** The loop's termination comment ("nothing keeps injecting new work into a coordinator... at this point in the app's lifecycle," `SessionPersistenceCoordinator.swift:552-554`) is false: `SessionController`'s live tick loop keeps firing during flush and a case-crossing tick still chains a new `pendingWrite` (`:250`), forcing another loop iteration — precisely the premise of the commit's own new wake test. Not an actual hang (bounded by finite remaining transitions + the external 5s `terminateFlushTimeout`), but the 10th+ consecutive round of a comment narrating a mechanism the code doesn't have on this surface.
- **[F122]** `waitUntilWriteBegins(atLeast:)`'s counter redesign is dead generality — every call site in the repo uses the default (`threshold == 1`), behaviourally identical to the deleted one-shot flag; the justifying comment describes a need (`atLeast: 2`) no test exercises.
- **[F123]** The F80 test's `slowWrites: 2` comment (`SessionPersistenceLifecycleRaceTests.swift:546-551`) restates the same shared-budget reasoning error F88 was raised to fix: "both writes slow" only holds in the fixed build; under the mutation, flush's and the wake's writes race for the same slot. The test's conclusion happens to survive both resume orders — a comment defect, not a detector defect — but should state the order-independence argument that actually holds.
- **[F125]** `onDrainBegan` now fires once per flush *iteration* (not once per flush), but both consuming tests install a one-shot `CheckedContinuation` resumer without nilling the hook from inside the closure — currently unreachable, but a future case that lets flush loop while the hook is installed would crash the suite with a double-resume trap instead of a clean failure.
- **[F126]** Guard 2 (`lastAttemptedSnapshot != nil`, `SessionPersistenceCoordinator.swift:563`) is self-satisfying from the loop's second iteration onward, since `:568` unconditionally sets it on iteration 1 — reads as per-iteration protection but is a first-pass-only check; should be hoisted above `while true`.

## AC coverage

All 13 ACs trace end-to-end to code and to a non-tautological test across the `desktop-app` surface (full per-AC table in the stage-1 reviewer's report). AC-01, AC-02, AC-05 move to **PARTIAL** this round (F110, F112, F113/F124, F120); every other AC remains SATISFIED. No user story or AC dropped out of the chain. Contract fidelity holds: `data-model.md`'s entities match the `@Model` types field-for-field; ADR-0002/0003/0004/0005 all hold on the changed surface; `timer-core` untouched, consumed read-only.

## Checked and clean

`flushBeforeExit`'s loop terminates, cannot deadlock, is externally bounded, and preserves AC-06b's record-before-advance ordering. The F91 fix does not re-open F85/F64. The wake path cannot reach a confirmation banner in the ordinary case (AC-02's silence holds, asserted by a live test). No test disabled, skipped, or weakened in `39a2676`; every changed test fails under the mutation it names except F90/F100's reissue half (F110/F120 above). No `print`/`os_log`/`NSLog`/`debugPrint` anywhere in the changed packages — §6.1 privacy holds. `data-model.md`/`contracts/` untouched. §8-deferred F18–F20 remain deferred by decision. `hasSeenLiveInput` has no orphaned references.

## Resolution

All 8 findings (F110, F112, F113/F124, F120, F121, F122, F123, F125, F126 — 9 counting F113/F124 separately) → **fix now** (Tech Lead, 2026-08-06). None deferred, none dismissed. Matches every prior round's resolution pattern (rounds 1–9 were 100% fix-now).

- **F110, F120** — strengthen the regression tests for F90 and F100's reissue half so each actually discriminates the fix it claims to pin, matching this round's own recurring lesson (F83→F105, F81→F88).
- **F112, F113/F124** — tighten `liveInputGeneration`'s bump guard against case-crossing ticks, and replicate `restore()`'s `schemaVersion` check on the wake path (or have the wake path defer to it) so an incompatible-version snapshot cannot be announced as a successful resume.
- **F121, F122, F123, F125, F126** — cheap, well-cited hygiene: correct the false termination comment, drop or exercise the dead `atLeast` parameter, correct the `slowWrites: 2` comment, harden the `onDrainBegan` test hook against a future double-resume, hoist guard 2 above the loop.

## Gate

**CHANGES REQUESTED** — F110, F112, F113/F124, F120–F126 return to `implement`. Ship is blocked until all are green, prioritizing F113/F124 (AC-05 announced-as-resumed defect) and F110/F120 (the test-adequacy gaps protecting AC-02's exit-durability fix) first. Re-review the changed surface afterwards.
