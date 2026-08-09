# Review (round 13) — session-persistence — 2026-08-08

**Verdict: CHANGES REQUESTED**

| | |
|---|---|
| Scope | `git diff 634589d..HEAD` — the round-12 fix delta (`6b688fe` F134/F135, `26c7ad4` F136, `c21b6b7` F140, `5da2d41` F141, `a4c214b` F142, `3352c93` tracker), read against the whole feature diff `git diff main...HEAD` (base `6d5870ec4de7e29cf339e25576fe0a22c4727d15`) |
| Reviewers | two clean-context `sdd:reviewer` passes (opus, effort high): stage-1 round-12 closure re-verification + whole-AC-set trace; stage-2 concurrency/comment-truth/test-adequacy/convention over the delta |
| Gate | `make vet` clean; `make test` exit 0 |
| Dispatcher cross-checks | Independently re-read every cited line myself before accepting either report: confirmed the guard is at `SessionPersistenceCoordinator.swift:562` (not the `:564` a new comment cites) and the `defer` is at `:349` (not `:336`); confirmed the "cited by function name" convention paragraph is now at `:72` (not the `:62-65` a new test comment cites); scanned every stored property in `SessionPersistenceCoordinator` and confirmed `controller` (`:14`) is unannotated and view-unread, and independently confirmed `sad.md`/`public-api.md`/`api-sync-report.md` all name `previewReconcile` accurately against `TimerEngine.swift:274-284` |

## Round-12 closure verdicts

| # | Verdict | Note |
|---|---|---|
| F134 | **CLOSED** | The dead branch at the old `SessionPersistenceCoordinator.swift:397-419` is deleted. Reachability re-derived independently, not taken on the round-12 claim: every way to leave `.idle` before that point — Engineer command (`userCommandGeneration > 0`, caught above), tick (`syncTickLoop` never starts from `.idle`), wake (`guard hasCompletedRestore` inert for the whole first `restore()`), autostart (`autoStartEnabled: false`) — is already excluded. See F146 for the comment's over-absolute wording of this same argument. |
| F135 | **PARTIAL (third time)** | The 4 round-12-named properties are annotated and verified view-unread. But the fix again closed the enumerated list, not the rationale: `controller` and `SessionController.engine` meet the identical criterion and remain unannotated (F145), and the shared rationale sentence itself now miscounts ("seven" vs. the type's actual twelve non-UI stored properties). |
| F136 | **CLOSED** | Hand-traced the mutation `advancingTo: advanced` → `advancingTo: snapshot`: `savedSnapshots.last.title` flips from `"started during launch"` to the stale stub's `"deep-work block"`, failing the new assertion at `SessionPersistenceLifecycleRaceTests.swift:1149`. Genuinely discriminating, not cosmetic. |
| F140 | **CLOSED** | `sad.md:45`, `public-api.md:239-244`, and `api-sync-report.md:84` (row F6) all name `previewReconcile` accurately against `TimerEngine.swift:274-284`. See F147 for a minor miss in the same edit (stale `updated_at`). |
| F141 | **PARTIAL** | The stale `(:534)` is gone and its replacement (`freshestSnapshotForWake()`'s own call) is true. But the same sentence introduces a fresh stale citation of its own (`SessionPersistenceCoordinator.swift:62-65` → actual `:72`) — see F143. |
| F142 | **CLOSED** | Hand-traced deleting `guard hasCompletedRestore`: the now-seeded reconcilable snapshot (`schemaVersion` current, all durations non-negative) lets the early wake reconcile and write, failing both `Issue.record` and `#expect(savedSnapshots.isEmpty)`. The test now discriminates the guard, matching its doc's claim. |

No round-12 fix introduced a stage-1 (AC-blocking) regression on the surface it touched.

## AC coverage

All 13 ACs trace end-to-end to code and a non-tautological test across the `desktop-app` surface (full per-AC table produced by the stage-1 reviewer, spot-checked by me against `tasks.json`'s AC→task map). AC-01 through AC-10 (incl. AC-05b, AC-06b, AC-09b) remain SATISFIED. No AC in spec.md §5 is marked `added-by-fix`, so that extra-strict clause has no target this round. No user story or AC dropped out of the chain; no file outside `SessionPersistenceCoordinator.swift` / the test suite changed this round, so the surfaces untouched by round-12 remain SATISFIED per round 12.

## Findings (all stage 2 — non-blocking)

Both reviewers independently converged on overlapping issues; findings below are deduplicated and renumbered against the shared F1–F142 ledger.

- **[F143]** The round-12 comment fixes shipped three fresh stale line-number citations — the same defect class F141 was raised to fix, in the same commit. `SessionPersistenceCoordinator.swift:414` cites the `hasCompletedRestore` guard as `` `:564` `` (actual `:562` — `:564` is now the "Drain any in-flight transition write" comment); `:415` cites `restore()`'s `defer` as `` `:336` `` (actual `:349` — `:336` is inside `freshestSnapshotForWake`'s doc); `SessionPersistenceLifecycleRaceTests.swift:580-581` cites "this file's own stated convention (`SessionPersistenceCoordinator.swift:62-65`)" — that paragraph is now at `:72-75` (`:62-65` is `pendingWrite`'s opening sentence). All three were already wrong at the moment they were committed. Sixth consecutive round in which a comment-truth fix introduces a fresh comment-truth defect.
- **[F144]** The comment block surviving directly above the deleted branch (`SessionPersistenceCoordinator.swift:364-380`) still narrates the deleted branch's rationale as if current. Three claims are now false against the code: it says judgment happens by counter "OR current state" (`:364-365`) when only the counter remains; it argues a racing wake "must still win" over a stale snapshot (`:371-373`, citing F64) when F128 already made that scenario structurally unreachable; and it says "the `!= .idle` branch just below catches it instead" (`:379-380`) when no such branch exists anymore. A reader trusting `:364-380` concludes `restore()` has a state-based guard it does not have.
- **[F145]** F135's `@ObservationIgnored` fix (previously flagged as F132, "closed the list, not the rationale") recurred a third time. `controller` (`:14`, weak var, read on every method entry, view-unread) and `SessionController.engine` (`:17`, mutated on every command *and every tick* — strictly higher registrar traffic than `lastCase`, the property the whole rationale is built on) meet the identical "no view reads it" criterion and remain unannotated. Independently, the shared rationale sentence (`:28`) claims "this type's **seven** non-UI stored properties" — the type actually has twelve non-UI mutable stored properties; "seven" was round 11's enumerated list, not the type, and four more `@ObservationIgnored` doc comments (`:35-37`, `:50-51`, `:57-58`, `:209-210`) now point back to that same miscounted sentence.
- **[F146]** F134's replacement comment (`SessionPersistenceCoordinator.swift:410-418`) asserts an unconditional invariant — "**nothing** can move `controller.state` off `.idle` between entry and here" — that only holds for `restore()`'s *first* call per coordinator. `hasCompletedRestore` flips `true` via `defer` on return, so on a second call the guard at `:562` is already open and a concurrent `realignAfterWake()` could reconcile mid-read. Production is safe (`FocusBarApp.swift:85` issues exactly one `restore()` on exactly one `attach`ed controller), but the comment states no such precondition, and the test suite does call `restore()` twice on one coordinator (`SessionPersistenceWriteFailureDeliveryTests.swift:195-196`).
- **[F147, low]** `docs/features/timer-core/contracts/public-api.md:5` and `docs/features/timer-core/contracts/api-sync-report.md:4` both still read `updated_at: "2026-07-05"` despite both being edited this round (F140) to add `previewReconcile` and row F6. The timer-core contract owner has no date-based signal the frozen contract moved.

## Checked and clean

`previewReconcile`'s value-copy safety re-verified (`TimerEngine` is a `struct`, `TimerEngine.swift:274-284`). The F127 write chain still persists `advancingTo: advanced`, now pinned by F136. `wakeRacingRestoreReadDoesNotEraseUnrestorableEvidence` unaffected by the F134 branch deletion and still discriminates the F128 guard. Every stored property in `SessionPersistenceCoordinator` accounted for: `pendingNotice` correctly left observable (the popover seam's geometry test depends on it), `store`/`controller` are `let`/reference-identity concerns outside `@ObservationIgnored`'s scope except as noted in F145. No `print`/`NSLog`/`os_log`/`Logger`/`debugPrint` in changed files. No test disabled, skipped, or weakened; the delta only adds assertions and seeding.

## Resolution

All 5 findings (F143–F147) → **fix now** (Tech Lead, 2026-08-08), matching every prior round's resolution pattern (rounds 1–13 are 100% fix-now for surviving findings). None deferred, none dismissed.

- **F143** — replace all three citations with symbol names (`performWakeRealignment`'s `hasCompletedRestore` guard; `restore()`'s own `defer`; `pendingWrite`'s doc comment), per the file's own stated convention.
- **F144** — rewrite `:364-380` to state only the single surviving condition, folding the F128 unreachability argument in rather than leaving the old disjunction's rationale standing underneath a removal note.
- **F145** — annotate `controller` and `engine` `@ObservationIgnored`, and replace the "seven" count with a rule that does not require recounting on every future change (e.g. "every property except `pendingNotice`, which the popover reads, and `state`").
- **F146** — qualify the comment with its unstated precondition: the invariant holds because `AppComposition` issues exactly one `restore()` per coordinator; a second call would reopen the window.
- **F147** — bump both `updated_at` fields to `2026-08-08` in the same commit that touches them.

## Gate

**CHANGES REQUESTED** — F143–F147 return to `implement`. All are cheap, well-cited hygiene items; none is AC-blocking. Re-review the changed surface afterward.
