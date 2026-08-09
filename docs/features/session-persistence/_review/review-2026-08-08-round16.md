---
status: Draft
owner: "Tech Lead"
updated_at: "2026-08-08"
feature_size: "M"
---

# Review (round 16) — session-persistence — 2026-08-08

**Verdict: CHANGES REQUESTED**

| | |
|---|---|
| Scope | `git diff 3a3b8bc..HEAD` — the round-15 fix delta (`4b9066a` F154/F155), 3 files, +40/−20: `SessionPersistenceCoordinator.swift` (two comment blocks, no executable line), `SessionPersistenceLifecycleRaceTests.swift` (one `clock.advance`, comment + assertion-message rewrites), `tasks/tracker.md` (R72/R73). Read against the whole feature diff `git diff 6d5870ec4de7e29cf339e25576fe0a22c4727d15..HEAD` (66 files, +8932/−68) |
| Reviewers | One clean-context `sdd:reviewer` dispatch (opus, effort high). It read `spec.md` §4/§5, `sad.md` §6 + `target_surfaces`, `data-model.md`, `contracts/`, ADR-0001–0005, `test-plan.md`, `tasks.json` and the round-13/14/15 records itself — no paraphrase from this context |
| Gate | `make vet` clean (exit 0, both SwiftPM packages). `make test` exit 0 — FocusCore + FocusData SwiftPM suites (24 tests, 4 suites) and the `xcodebuild` app-bundle suite green; the reviewer's independent run counted **153 tests in 32 suites**, `** TEST SUCCEEDED **` |
| Dispatcher cross-checks | Independently traced both rewritten comment blocks against the code before reading the reviewer's report: confirmed `performWakeRealignment`'s guard at `:557` with its F128-citing doc at `:545-556`, and that `hasCompletedRestore` flips only in `restore()`'s `defer` (`:360`) so it is false for the whole first read window. Hand-traced F155's arithmetic (stub `.focus(1500)` @ `capturedAt = T0`; wake at `T0+300` → 1200; un-guarded second read at `T0+360` → 1140). After the report: confirmed the coordinator is `@MainActor` (`:9`) so two overlapping `restore()` calls interleave at the `:362` await and both pass the `:359` guard (F156); confirmed `syncTickLoop` sleeps on **real** time (`Task.sleep(for:)`, `SessionController.swift:162`) with the default `tickInterval: .seconds(1)` (`:54`) and that `tick()` recomputes through the engine (`:109`), making F157's window wall-clock dependent; confirmed the `tickInterval: .seconds(3600)` precedent at `SessionPersistenceLifecycleRaceTests.swift:976`. |

## Round-15 closure verdicts

| # | Verdict | Note |
|---|---|---|
| F154 | **CLOSED for `:369-377`; the sibling block it also edited shipped a fresh defect (F156)** | The pre-branch rationale now holds sentence-by-sentence: `origin == .timer` really is excluded (`attach`'s closure, `:304`, bumps only on `.command`; `StateChangeOrigin` has exactly two cases, `SessionController.swift:41-46`), `performWakeRealignment`'s own `guard hasCompletedRestore else { return }` is at `:557` with its F128-citing doc at `:545-556`, and `hasCompletedRestore` is false for the entire first read window regardless of F148. The citation now names the right guard, correctly dated to round 11. The dead-branch note's rewrite (`:406-413`) is where the new defect landed — see F156. |
| F155 | **CLOSED, mutation-verified** | `DelayedSessionStoring.saveLiveSnapshot` / `recordCompletedFocus` never touch `stubbedSnapshot`, and `samplesRowAtCompletion` defaults `false` (`SessionPersistenceLifecycleRaceTests.swift:143-152, 168-175`), so an un-guarded second read returns the stub (`capturedAt = T0`, `.focus(1500)`) and `reconcile` at `T0+360` yields `1500 − 360 = 1140`. Deleting `guard !hasCompletedRestore else { return }` fails the test at **both** `:462` (`afterSecondRestore → 1140.0 seconds`) and `:466` — the state assertion now genuinely discriminates, and the message's `.seconds(1140)` claim is exact. The added advance sits at `:450`, after the `afterWake == .seconds(1200)` assertion (`:441`) and after `writesAfterWake` is captured (`:442`), so it invalidates nothing earlier. |

## AC coverage

**No AC regression, and the full set still reaches code + test.** The coordinator hunks are 100% comment lines; the only executable change in the delta is a `clock.advance` inside one test. No change to `spec.md`, `sad.md`, `data-model.md`, `contracts/`, or `tasks.json`.

Re-traced independently rather than carried forward from round 14: **all 13 ACs** (AC-01, 02, 03, 04, 05, 05b, 06, 06b, 07, 08, 09, 09b, 10) reach `tasks.json` (every AC maps to ≥1 done task), production code, and a discriminating test on the single `desktop-app` surface — e.g. AC-04 → `SessionPersistenceCoordinatorTests.swift:195` + `restore()`'s `previewReconcile` branch (`SessionPersistenceCoordinator.swift:390`); AC-06/06b → `SessionPersistenceRestoreMatrixTests.swift:187-217` + `SessionStoreTests`; AC-09b → `SessionPersistenceRestoreMatrixTests.swift:69` + `TimerEngine.reconcile`'s `clampedElapsed`; AC-08 is entitlement-only (`App/FocusBar/FocusBar.entitlements`, `project.yml:39`) with the documented manual evidence in `reports/2026-08/ac-08-sandbox-container-evidence.md` plus the leak guard `CompositionDegradedStoreTests.swift:43`, exactly as `sad.md:242` and the test plan say. **All six user stories** (US-01–US-06) have ≥1 AC and a §6 flow; US-06/AC-08 correctly has none (OS boundary, `sad.md:227-229`). No AC carries `added-by-fix`. Nothing dropped out of the chain.

## Findings (both stage 2 — non-blocking on AC)

- **[F156, medium]** `SessionPersistenceCoordinator.swift:412-413` — the rewritten dead-branch note asserts a concurrency guarantee F148's guard does not provide. It ends "the guard at the top of this function (round 14, F148) closes that too, **so no caller can reach this point except exactly once**". `hasCompletedRestore` is a *completion* flag set by `defer` on return (`:360`), not an in-flight flag, and `:359`'s guard reads it before the first `await` (`store.loadLiveSnapshot()`, `:362`). Two **overlapping** `restore()` calls therefore both pass the guard — the reviewer verified this empirically against unmutated source in a scratchpad copy: with call A suspended in its read and call B started, the probe observed `reads=2, writes=2`, both calls reaching the reconcile at `:425` and both writing. This is a strict regression in comment truth introduced by this commit: the round-14 text it replaced ended with the accurate hedge "*If a future change reintroduces concurrent entry into this function, its regression test belongs here*", which the delta deleted. The same sequencing caveat applies to the parenthetical at `:375-377` ("only blocks a second call"). Not a behavior bug — no production call site issues a concurrent `restore()` (`FocusBarApp.swift:85` issues exactly one) — but it is an absolute invariant a future maintainer could build on. Ninth consecutive round in which the comment-truth fix commit ships a fresh comment-truth defect, and the first that is empirically disproven rather than merely arguable.
- **[F157, low]** `App/FocusBarTests/SessionPersistenceLifecycleRaceTests.swift:450` (with `:416`) — the new clock advance lets the test's own live tick loop manufacture exactly the value the failure message blames on a missing guard. `SessionController(clock: clock)` at `:416` takes the default `tickInterval: .seconds(1)` (`SessionController.swift:54`) and the tick loop is live from `:426` onward (state is `.focus`); it sleeps on **real** time (`Task.sleep(for:)`, `SessionController.swift:162`), not the `TestClock`. After `:450`, the engine's anchor is `T0+300` while `clock.now` is `T0+360`, so a tick firing anywhere between `:450` and `:462` sets `.focus(remaining: 1140)` — the assertion at `:462` then fails with *precisely* the 1140 its message attributes to "an un-guarded reconcile", while the write-count assertion at `:466` still passes (a same-case tick owes no write). Before this delta the clock never moved past the wake, so a stray tick recomputed the expected 1200 and was a no-op; the delta creates the exposure. Concrete scenario: ≥1 s of real-time scheduling delay between `:426` and `:456` under the parallel `xcodebuild` app suite → red build with a misleading diagnosis. AC-01/AC-07 regression coverage.

Tracker check: `tasks/tracker.md` R72/R73 accurately describe what the commit did — both the F154 citation correction and the second, self-found misattribution in the dead-branch note, and F155's 60 s advance with its 1140 consequence. R72 does not record that the same edit dropped the concurrency hedge (F156). The line ranges R72 quotes (`:369-377`, `:410-416`) are pre-fix/approximate but not misleading.

## Meta-observation

Rounds 14 and 15 each diagnosed the same pattern — a standing narrative block that regenerates a comment-truth defect every time it is rewritten in place — and each chose to *trim* it further. Round 15's trim produced F156 in the trimmed block. The dead-branch note has now been written or rewritten in rounds 12, 13, 14 and 15, and has been factually wrong on re-read after three of those four. This round's resolution stops rewriting it: the note documents a branch that no longer exists, and the live precondition it keeps trying to restate is already carried, enforced, at the guard itself (`:354-358`). Deleting it removes the surface that keeps regenerating the defect rather than betting a fifth rewrite lands clean.

## Resolution

Resolved with the user via `AskUserQuestion` (2026-08-08):

- **F156 → fix now, by deletion.** Delete the dead-branch note at `:406-413` outright rather than correcting its wording. It narrates a branch removed in round 12; the guard's own doc at `:354-358` states the live precondition where it is enforced. Nine consecutive rounds of in-place rewriting is the evidence that the block, not any one round's carelessness, is the defect source. Any concurrency caveat that survives belongs at the guard, not here.
- **F157 → fix now.** Construct the controller as `SessionController(clock: clock, tickInterval: .seconds(3600))`, the precedent already used for this exact reason at `:976` in the same file. Removes the wall-clock-dependent flake without weakening either assertion.

## Gate

**CHANGES REQUESTED** — F156–F157 return to `implement`. Neither is AC-blocking: all 13 ACs and all six user stories remain covered end-to-end, and both suites are green. Both fixes are one-line edits. Re-review the changed surface afterwards.
