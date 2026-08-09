---
status: Draft
owner: "Tech Lead"
updated_at: "2026-08-08"
feature_size: "M"
---

# Review (round 14) — session-persistence — 2026-08-08

**Verdict: CHANGES REQUESTED**

| | |
|---|---|
| Scope | `git diff 189a35d..HEAD` — the round-13 fix delta (`5099adf` F145, `d8d1453` F143/F144/F146, `f5cdc32` F147, `76d37d1` tracker), read against the whole feature diff `git diff 6d5870ec4de7e29cf339e25576fe0a22c4727d15..HEAD` |
| Reviewers | two clean-context `sdd:reviewer` passes (opus, effort high): stage-1 round-13 closure re-verification + whole-AC/user-story trace; stage-2 `@ObservationIgnored`-safety / comment-truth / concurrency / test-adequacy over the delta |
| Gate | `make vet` clean (exit 0); `make test` exit 0 (FocusCore + FocusData SwiftPM suites + `xcodebuild` app bundle) |
| Dispatcher cross-checks | Independently re-read every cited line before accepting either report: confirmed `pendingWrite`'s doc (`:76-79`) does state the "cited by function name" convention the test now invokes; confirmed `previewReconcile` (`TimerEngine.swift:281-284`) is a genuine non-mutating scratch-copy operation (`TimerEngine` is a `struct`); confirmed no view reads `SessionController.engine` or `SessionPersistenceCoordinator.controller` (`MenuBarController.swift:74-75`, `PopoverView.swift:17,22`, `ControlsView.swift:13` only ever read `state`/`pendingNotice`); independently re-derived the `attach`-closure race that falsifies `hasCompletedRestore`'s `pendingWrite`-is-nil claim (`:307-308` vs `:206-208`); confirmed `store`/`tickInterval` are `let` (outside `@Observable`'s tracking, but still contradicting the new rule's literal wording) |

## Round-13 closure verdicts

| # | Verdict | Note |
|---|---|---|
| F143 | **CLOSED** | All three stale line-number citations replaced with symbol names and all three resolve true: `performWakeRealignment`'s `hasCompletedRestore` guard (actual `:569`), `restore()`'s own `defer` (actual `:352`), and `pendingWrite`'s doc comment (`:76-79`) all match what the citing text says. `grep` for any `swift:[0-9]` / `` `:[0-9]` `` pattern across the three touched files returns only one hit — a historical mention of the already-removed `:534`, describing a past defect, not citing anything live. No new line-number citation was introduced this round. |
| F144 | **CLOSED**, replacement text has its own defect | All three named false claims (the "OR current state" disjunction, the F64 "must still win" argument, "the `!= .idle` branch just below") are gone from `:367-384`; the surviving condition is stated alone and matches `:385`. But the rewritten tick paragraph (`:381-384`) is itself inaccurate — see F150. |
| F145 | **PARTIAL (fourth time)** — annotations closed, rationale wording still wrong | `controller` (`:17-18`) and `SessionController.engine` (`SessionController.swift:20-21`) are now annotated; every mutable stored property in both types is `@ObservationIgnored` except the genuinely view-read `pendingNotice` and `SessionController.state`. Behaviorally safe — traced every UI read site, none touches `engine`/`controller`. But the replacement rule text at `:32-37` is itself falsified by `store`/`tickInterval` (both `let`, unannotated, view-unread) — see F151. |
| F146 | **CLOSED**, sibling inconsistency | `:420-423` states the true precondition (`AppComposition.wirePersistence` issues exactly one `restore()` per coordinator, `FocusBarApp.swift:85`). But the same commit restates the invariant unqualified 45 lines earlier at `:374-377` — see F149. |
| F147 | **CLOSED**, adjacent field over-claims | Both `updated_at` fields read `2026-08-08` as asked. But `api-sync-report.md`'s `last_reconcile` field — not in scope for F147 — was overwritten to claim a drift-reconcile ran that day, when only a hand edit (F6) happened — see F153. |

## AC coverage

All 13 ACs (AC-01 through AC-10, incl. AC-05b, AC-06b, AC-09b) trace end-to-end — spec → `sad.md` §6 flow → contract/data-model → `tasks.json` task → production `file:line` → a genuinely discriminating test — across the single `desktop-app` surface. All six user stories (US-01..US-06) have ≥1 AC and a §6 flow; US-06/AC-08 correctly has no sequence flow (an OS entitlement boundary, not a message exchange, per `sad.md:227-229,242`), matching its design. No AC carries `added-by-fix`. No AC regressed from round 13; no user story or AC dropped out of the chain. Full per-AC table produced by the stage-1 reviewer, cross-checked against `tasks.json`.

## Findings (all stage 2 — non-blocking)

Both reviewers independently converged on overlapping locations with different numbering; findings below are deduplicated and renumbered against the shared F1–F147 ledger.

- **[F148]** `SessionPersistenceCoordinator.swift:420-423` documents that a second `restore()` call on the same coordinator reopens the `.idle`-clobber window F128 otherwise closes structurally — but nothing enforces the one-call precondition. `App/FocusBarTests/SessionPersistenceWriteFailureDeliveryTests.swift:195-196` already calls `restore()` twice on one coordinator (sequentially, no wake in flight, so it doesn't currently exercise the window unsafely — but nothing stops a future caller from doing so unsafely). F128/F134 both chose to make earlier hazards in this same function *structurally* impossible rather than merely documented; this is the one precondition in `restore()` still resting on caller discipline alone.
- **[F149]** `SessionPersistenceCoordinator.swift:374-377` states "`performWakeRealignment` cannot run at all until this function returns … so no wake can move `controller.state` during this read" as an unconditional fact, while the same commit correctly qualifies the identical claim 45 lines later at `:420-423` ("only for the single `restore()` call … a second call would reopen this window"). A reader arriving at `:374-377` first takes the absolute (wrong) form.
- **[F150]** `SessionPersistenceCoordinator.swift:381-384` (F144's replacement text) is a non sequitur and mischaracterizes an unsafe path as correct. It reasons "a tick cannot leave the engine `.idle` … so a tick landing during this read cannot trip this branch either way" — but the branch at `:385` is gated on `userCommandGeneration > 0`, which is irrelevant to idle-ness; the real reason a tick can't trip it is that `origin == .timer` never bumps that counter (`attach`'s closure, `:301`). Separately, the sentence calls the fall-through to `controller.reconcile(snapshot)` "exactly what it should do" — if a tick-advanced controller ever did reach that line, it would clobber a live counting session with the stale stored row (the exact F16/F103 hazard this function exists to prevent). It's unreachable only because a counting state requires a prior Engineer command first (auto-start is off), which already trips the branch above — the same unreachability argument, not a correctness argument for the fall-through itself.
- **[F151]** `SessionPersistenceCoordinator.swift:32-37`'s new rule ("every stored property is `@ObservationIgnored` unless a view reads it directly … today that is `pendingNotice` alone. Verify against the rule, not against a count") is falsified by two counterexamples on its own page: `store` (`:13`, `private let`, view-unread, unannotated) and `SessionController.tickInterval` (`SessionController.swift:24`, `private let`, view-unread, unannotated). Both are correctly left unannotated — `@Observable` never instruments `let` stored properties — but the rule as written invites exactly the miscount it was written to end. Separately, `SessionController.swift:19` imports this rule by pointing at `SessionPersistenceCoordinator.lastCase`'s doc, whose worked example names `pendingNotice`; `SessionController`'s own view-read property is `state`, not `pendingNotice`.
- **[F152]** `SessionPersistenceCoordinator.swift:206-208` (`hasCompletedRestore`'s doc) claims "`pendingWrite` is `nil` for the whole of `restore()`'s disk read — it is only assigned once `chainedThrowing` runs, which happens AFTER the read completes." `attach`'s closure (`:307-308`) assigns `pendingWrite` directly on any Engineer-issued state change, independent of `chainedThrowing` — exactly the F16/F54 race `restore()`'s own comment describes 160 lines later (`:361-365`). So during a raced restore, `pendingWrite` is not guaranteed nil and `chainedThrowing` is not the only assignment site. The guard-2 conclusion this paragraph supports still holds; only the stated premise is over-broad.
- **[F153, low]** `docs/features/timer-core/contracts/api-sync-report.md:7`'s `last_reconcile` field was overwritten from `"2026-07-05 — data-model.md gained Snapshot.capturedAt; F1 closed"` to `"2026-08-08 — session-persistence added previewReconcile; F6 closed"`. No `/sdd:api --reconcile` drift check ran on 2026-08-08 — F6 (`:84`) records a hand edit to `public-api.md` §2, not a reconcile run. Round 13 asked only for `updated_at` to move; `last_reconcile` now over-claims a check that didn't happen, and the true last-reconcile date is only recoverable from prose.

## Meta-observation (both reviewers, independently)

This is the **seventh consecutive round** in which a comment-truth fix commit ships a fresh comment-truth defect in the same commit (F130→F141→F143→F150/F152). F143 (line-number citations) is now structurally closed — the file has no bare line-number citations left, only symbol names. The residual class is *rationale prose* in `restore()` (`:361-425`), rewritten across four separate rounds and now ~65 lines of historical argument wrapped around what is functionally a 1-line guard. Per the resolution below, this round's fix also trims that block rather than patching it a fifth time.

## Resolution

Resolved with the user via `AskUserQuestion` (2026-08-08):

- **F148 + F149 → fix now, structural.** Add `guard !hasCompletedRestore else { return }` at the top of `restore()` (after the `guard let controller` at `:351`, before the `defer`). This makes the "nothing can move `controller.state` off `.idle`" invariant provably true for *every* call, not just the first, and resolves F149 as a side effect — the unqualified claim at `:374-377` becomes literally true instead of needing a second qualification.
- **F150, F151, F152 → fix now, AND trim the `restore()` rationale block.** Fix each comment-truth defect individually, and cut `SessionPersistenceCoordinator.swift`'s `:361-425` historical-argument block down to the single surviving reason plus a pointer to the review ledger (per the meta-observation above) — the standing narrative is the mechanism keeping this defect class alive, not any one round's carelessness.
- **F153 → fix now.** Restore `last_reconcile` to its true prior value; the F6/`previewReconcile` edit stays recorded in the findings table where it already lives.

## Gate

**CHANGES REQUESTED** — F148–F153 return to `implement`. All are cheap, well-cited hygiene items; none is AC-blocking. Re-review the changed surface afterward.
