# Review — settings-presets — 2026-08-24 (round 8)

**Verdict: CHANGES REQUESTED**

| | |
|---|---|
| Scope | `git diff 7ffbd12..HEAD` on `sdd/settings-presets` — re-review of round 7's fix commit `a72fdb7` against `_review/review-2026-08-24.md` (round 7, R7-1…R7-17) |
| Diff stat | 79 files, whole feature (`7ffbd12..HEAD`); production + test surface unchanged in shape from round 7, `a72fdb7` itself touched ~20 files |
| Reviewers | three clean-context `sdd:reviewer` passes (opus, effort high, run in parallel, whole-feature diff, independent of each other): (1) stage-1 §4 US + §5 AC end-to-end traceability by mutation/probe testing; (2) stage-2 quality/conventions/boundaries/error-handling/security/mechanization-honesty; (3) test adequacy (decorative tests, untested production seams, NFR assertion honesty, test isolation) |
| Baseline read | `spec.md` (§4, §5, §6, §8), `sad.md` (§5, §6, §8, §10, §11, `target_surfaces`), all three Accepted `adr/`, `data-model.md`, `migrations/`, `test-plan.md`, `tasks.json`, `tasks/tracker.md`, all `tasks/T*.md`, `CONTEXT.md`, `docs/features/timer-core/contracts/public-api.md`, `CLAUDE.md`, `Makefile`, `.github/workflows/ci.yml`, `docs/user-guide/presets.md`, all seven prior `_review/` records |
| Gate | `make vet` → clean; `make test` → **green**, re-run independently by this pass (twice, before and after all three reviewers' mutation probes) and by all three reviewers: FocusCore 88/88, FocusData 39/39, app bundle `xcodebuild test` exit 0 (308 tests) |
| Prior-round findings | All 17 of round 7's findings (R7-1…R7-17) independently re-verified: 10 genuinely **RESOLVED**, 1 (**R7-8**) fixed in production code but its regression test cannot fail from the mutation it targets (corroborated by all three reviewers), 3 (**R7-5, R7-16, R7-17**) resolved-with-a-residual, 1 (**R7-6**) fixed the window-wedge half but left a fresh AC-10 gap on the same code path, 1 (**R7-12**) half-applied (validator messages fixed, the AC-07 timing-note copy not) |

## Trace summary

Round 7's core behavioral fixes hold under mutation: R7-1's value-vs-membership baseline for the live-edit gate, R7-2's `.settingsUnreadable` notice on a nil read from an undurable store, R7-3's gate wiring for `check-single-settings-container`, R7-4's `resyncContent` composition test, and R7-9/R7-10/R7-11's doc/hygiene fixes were each independently re-confirmed genuine by mutating the fix back out and watching the expected test go red. All 8 §4 user stories still reach ≥1 AC and a §6 flow; all 14 §5 ACs still reach a task, production code, and at least one test spanning every `target_surfaces` layer.

Against that, round 8 found four classes of gap:

**A fresh AC-10 defect inside round 7's own fix.** R7-6 fixed the settings window's unclosable-on-a-hung-write defect by racing the commit against `terminateRestoreTimeout`, but the timeout branch never tells `SessionPersistenceCoordinator` the write failed — `pendingSettingsNotice` stays `nil`, `consecutiveSettingsWriteFailures` stays 0, and the window's own doc comment ("a timeout is treated exactly like a `false` result … the Engineer sees the same failure notice a fast rejection would show") is false on its own code path. Mutation-proven with a 30-second write delay: the first close attempt does nothing with zero feedback, the second closes and the edit is silently gone. This is the same fresh-defect-inside-a-fix pattern every round since round 6 has shown — R7-6 closed the window-wedge half of the finding and reopened a narrower AC-10 gap on the exact same guard.

**A mechanization gap in the AC-12 guard's own coverage, plus a corroborated-by-all-three finding that R7-16's NFR isolation flag doesn't do what its comment claims.** The `check-single-settings-container` grep matches only the literal spelling `ModelContainer(` — a second container spelled `.init(` or bound through a typed `let` walks straight past it, mutation-proven. Separately, `-parallel-testing-enabled NO` (added specifically to isolate `RestoreLatencyTests`' wall-clock windows) was found absent from CI's `app` job by all three reviewers independently, and one reviewer went further and measured that the flag produces **identical** timing and concurrency locally with and without it — the Makefile's "load-bearing, not caution" claim is not supported by measurement on either axis (correctness of the claim, or the claim's presence in CI).

**Three untested production seams, continuing a pattern now in its fifth consecutive round** (round 4: F8/F9/F14; round 5: NEW-1a's seven sites; round 6: two of NEW-1a's own fixes; round 7: `resyncContent` and AC-04b's launch→segment path). This round's instances: the ⌘, menu command — AC-01b's only named settings entry point — is installed by `AppDelegate.applicationDidFinishLaunching` but asserted by no test that observes production's own `NSApp.mainMenu` assignment; `applicationShouldTerminate`'s settings-commit pass-through on ⌘Q has the identical gap; and R7-8's own regression test for `SessionController.start`'s throw-path guard passes even with the fix reverted, because the state it protects is unobservable from `.idle` and gets silently re-baselined by the next genuine start. All three were independently corroborated (R7-8 by all three reviewers).

**The remaining findings are notice-content honesty, test-strength residue, and hygiene.** AC-11's and AC-04b's required notice wording is asserted only for distinctness — both reduce to placeholders with the gate green. R7-7's regression test is tautological, R7-13's "at the boundary" case is one below the boundary it names, R7-12's AC-07 timing-note fix covers the validator messages but not the note copy itself, AC-04b's end-to-end segment proof (R7-5) still only echoes one pre-corrupted field rather than checking what a later segment actually latches, and R7-17's window-teardown fix covers one test case of four. A batch of stale citations and stale claims (frontmatter dates, a renamed test suite, an inverted-scope class doc, a CI job comment describing an already-superseded gate shape) rounds out the hygiene tail.

Verified clean and worth recording: `FocusCore` imports only `Foundation`; SwiftData stays inside `FocusData` and the app target; every store write still routes through `SessionPersistenceCoordinator`; no architecture-boundary violation, no concurrency/actor-isolation defect, and no security issue found by any of the three reviewers. `ViewTreeSearch`'s single caller still force-requires a non-empty result.

## Findings

Findings merge duplicate detections — several were independently found by two or three of the three reviewers, treated as corroboration rather than reported twice. Original reviewer IDs cited for traceability (S1 = stage-1/traceability, S2 = stage-2/quality, T = test-adequacy).

### Group 1 — behavioral defects + mechanization gaps (major)

- **[R8-1] major (S2) — a settings write that times out is silently discarded with no AC-10 notice, contradicting `commitOrTimeout`'s own doc comment.**
  `App/FocusBar/Settings/SettingsWindowController.swift` (`commitOrTimeout`). `.settingsWriteFailure` is produced only by `SessionPersistenceCoordinator.commitSettings`, which is still suspended inside the hung write when the timeout fires, so `pendingSettingsNotice` stays `nil` and `NoticeBannerView` never renders. Mutation-proven with `SpySettingsStoring.setWriteDelay` + a shortened `commitTimeout`: all four AC-10 signals stay silent through two close attempts. Violates AC-10. Fix: on the timeout branch, explicitly tell the coordinator (insert `.settingsWriteFailure` into `undurableNotices`, call `offerNoticeCandidate`) before `hasSurfacedCommitFailureSinceOpen` is set; add a test asserting the notice, not just closability.

- **[R8-2] major (S2) — the AC-12 single-container guard is a literal-string grep and does not catch the `.init(` spelling.**
  `Makefile` (`check-single-settings-container`). Mutation-proven: inserting a second container via `.init(` builds cleanly and the guard still exits 0. Violates AC-12 mechanization intent. Fix: widen the grep to catch both spellings, or reword the guard's claimed scope (Makefile comment, `sad.md` §11, `T14-*.md` DoD) to the exact spelling it actually covers.

- **[R8-3] major (S1 + S2 + T, triple-corroborated) — R7-16's NFR parallel-isolation flag is absent from CI and, per direct measurement, changes nothing observable even locally.**
  `Makefile` (`test-app`'s `-parallel-testing-enabled NO` + its "load-bearing, not caution" comment) vs `.github/workflows/ci.yml` (`app` job's bare `xcodebuild test`). One reviewer ran the full app bundle with and without the flag, parsing every test-start/test-end event: identical 12.0s total, identical max-6-concurrent, identical overlap at each of `RestoreLatencyTests`' three timed windows. Touches spec §6 NFR rows (restore ≤500ms, migration ≤2000ms). Fix: add the flag to `ci.yml`'s `app` job so the mitigation and the gate are the same artifact; investigate why the flag has no measured effect locally (Swift Testing's own default parallelism model may need a different lever — e.g. a test plan disabling parallelization, or `.serialized` at the suite level) and reword the Makefile comment to what is actually verified.

- **[R8-4] major (S1 + S2 + T, corroborated) — three production seams asserted by no test that observes production's own wiring.**
  (a) `App/FocusBar/FocusBarApp.swift` (`AppDelegate.applicationDidFinishLaunching`'s `SettingsMenuTarget` + `NSApp.mainMenu = AppComposition.makeAppMenu(target:)`) — AC-01b's only production settings command; existing menu tests build their own target and never observe production's assignment. Mutation-proven: deleting the whole block leaves the gate green. (b) Same file, `applicationShouldTerminate`'s `awaitingSettingsCommit: settingsWindowController?.pendingCloseCommit` pass-through — mutation-proven: replacing the argument with `nil` leaves the gate green. Touches AC-01b / AC-10 (a close-then-⌘Q losing the rhythm). (c) `App/FocusBarTests/SessionControllerTests.swift` (`rejectedStartLeavesStateUntouched`) vs `App/FocusBar/Session/SessionController.swift` (`start`'s throw-path guard) — mutation-proven: reverting the guard to its pre-R7-8 shape leaves the gate green, because the dirtied state is unobservable from `.idle` and gets silently re-baselined by the next genuine start. Fix: (a)/(b) expose a testable seam the delegate calls and assert production installs/wires it, the same rescue pattern already used for `wirePersistence`; (c) make the bookkeeping observable between the rejected start and the next one, or state plainly that the guard is doc-consistency-only and untestable through the current surface.

### Group 2 — notice content honesty (major)

- **[R8-5] major (T) — AC-11's and AC-04b's required notice wording is asserted only for distinctness, not content.**
  `App/FocusBar/Popover/NoticeBannerView.swift` (`text(for:)`, `.historyUnavailable` / `.settingsUnreadable`). Mutation-proven: replacing both strings with placeholders leaves the full 308-test gate green. AC-11 requires the message to say the history "could not be opened and has not been discarded"; nothing asserts that. Fix: content-substring assertions mirroring the pattern already used for `.settingsWriteFailure` and `.corruptedSettings`.

### Group 3 — behavioral minors

- **[R8-6] minor (S1) — AC-04's threshold validator gives a misleading message on integer-parse overflow, contradicting the spec's own "no upper bound" claim.** `App/FocusBar/Settings/RhythmValidation.swift` (`LongBreakThresholdValidator.validate`). Same shape as the AC-03/G9 fix already made for durations. Fix: give the parse-overflow case its own message, mirroring `RhythmDurationValidator.overflowErrorMessage`.
- **[R8-7] minor (S1) — spec.md's AC-07 text says `convertToBreak` "rests," but the engine opens the break immediately.** `docs/features/settings-presets/spec.md` §5 AC-07 vs `TimerEngine.convertToBreak`. Spec-wording fix, not a code bug — code already relies on the real (non-resting) behavior elsewhere. Fix: split AC-07's final clause so "the session rests" covers only ending early and reopening.
- **[R8-8] minor (T) — R7-7's regression test is tautological.** `App/FocusBarTests/SessionControllerTests.swift` (`endingEarlyRestsWithNoPendingAutoStartNote`) — once `state == .awaitingNext`, its second assertion is already guaranteed by its first. Fix: continue the scenario past a subsequent `startNext()` and assert on the new segment.
- **[R8-9] minor (T) — R7-13's "at the boundary" test is one below the boundary it names, and the exact ceiling is untested on both sides.** `Packages/FocusData/Tests/FocusDataTests/SettingsStoreTests.swift` (`atTheOverflowCeilingBoundaryIsStillAccepted` stores `maxFiniteSeconds - 1`). Fix: rename and add a case at exactly `maxFiniteSeconds` on both `SettingsStore.safeDuration` and `RhythmDurationValidator.validate`.
- **[R8-10] minor (S1 + S2 + T, triple-corroborated) — R7-17's AppKit-state fix covers one test case; three more in the same file still leak visible windows.** `App/FocusBarTests/SettingsWindowControllerTests.swift` (`showTwiceReusesTheSameWindow`, `windowBecomesKeyOnShow`, `hostedWindowContentRespondsToTheDrivenModel`, `failedCommitKeepsWindowOpen`). Fix: a shared teardown helper applied to every case that calls `show()`.

### Group 4 — residual test-strength gaps

- **[R8-11] minor (S1) — AC-04b's end-to-end segment proof still only echoes one pre-corrupted field, never `SessionController.lastAppliedSettings`.** `App/FocusBarTests/CompositionPersistenceTests.swift` (`corruptedStoredFieldNeverReachesAStartedSegment`). Fix: seed a multi-field corrupt row and assert `lastAppliedSettings` field-by-field after driving a started segment.
- **[R8-12] minor (T) — R7-12's fix covers the validator messages but not the AC-07 next-boundary note copy itself.** `App/FocusBarTests/SettingsViewTests.swift` (`notesStateTheirOwnTiming` asserts only a negative). Mutation-proven: blanking the constant to `"x"` leaves the gate green. Fix: add a positive content assertion.

### Group 5 — doc/hygiene

- **[R8-13] minor (S1 + S2) — `updated_at` stale on `sad.md`, `test-plan.md`, `data-model.md`** after round 7's fix commit edited their bodies.
- **[R8-14] minor (S2) — two stale symbol citations**: the composition test suite is `CompositionSettingsWiringTests`, not `CompositionPersistenceTests`, in `FocusBarApp.swift`'s doc + the Makefile comment; `spec.md` §8 / `sad.md` §11 cite `SettingsView.timingNotes`, the real symbol is `timingNoteTexts`.
- **[R8-15] minor (S2) — `RestoreLatencyTests`' suite header still claims the store-open/migration cost is "unmeasured" while a sibling test in the same file now measures it.**
- **[R8-16] minor (S2) — `tracker.md` repeats the "repo-wide" / `vet`-only guard claim `T14-*.md` and `sad.md` §11 already corrected in round 7.**
- **[R8-17] minor (S2) — `data-model.md` cites `SettingsStore`/`SettingsController` as AC-04b's enforcement point; it's actually `SessionPersistenceCoordinator.loadSettingsAtLaunch` via the two validators.**
- **[R8-18] minor (S2) — `SessionPersistenceCoordinator`'s class-level doc still scopes the "only path" invariant to `SessionStoring`; `commitSettings`' own doc already states the wider truth (both stores).**
- **[R8-19] minor (S2) — the `Makefile`'s `test-app` comment misattributes `SettingsWriteLatencyBenchmarkTests` (actually in `Packages/FocusData`) as one of the app bundle's two benchmarks.**
- **[R8-20] minor (T) — `ci.yml`'s `core`-job comment is stale (claims "FocusCore package suite" / "45 app tests"; `make test` now also runs the container guard and the full 308-test app bundle), and the job does not install `xcodegen`, which `test-app` requires.**

## Resolution

All 20 findings (R8-1…R8-20, several merging 2–3 independently-detected reports each), grouped into six `AskUserQuestion` rounds, decided → **fix now** (Andrii R, 2026-08-24):

- **AC-10 timeout gap (R8-1)** — wire the timeout branch to tell the coordinator explicitly and add a notice-asserting test.
- **AC-12 guard bypass (R8-2)** — widen the grep or reword the guard's claimed scope.
- **NFR isolation claim (R8-3)** — carry the flag into CI's `app` job; find a real isolation mechanism and reword the Makefile claim to what's measured.
- **Untested seams (R8-4)** — add composition-level tests for the ⌘, menu and terminate pass-through; make R7-8's bookkeeping observable.
- **Notice content gap (R8-5)** — add content-substring assertions for both notices.
- **Behavioral minors (R8-6…R8-10)** — fix the threshold overflow message, correct the AC-07 spec wording, strengthen R7-7 and R7-13's tests, extend the window-teardown pattern to all four cases.
- **Residual test gaps (R8-11, R8-12)** — strengthen the AC-04b segment proof and the AC-07 note-copy assertion.
- **CI core-job risk (R8-20)** — install `xcodegen` in the `core` job too and correct the stale comment.
- **Doc hygiene batch (R8-13…R8-19)** — correct all stale citations, dates, and scope claims.

None deferred, none dismissed.

## Gate

**CHANGES REQUESTED** — the 20 findings above return to `implement`, prioritizing **R8-1** (the fresh AC-10 defect inside round 7's own fix), then **R8-2 / R8-3** (mechanization gaps in guards this feature added specifically to close prior findings), then **R8-4 / R8-5** (untested production seams and unasserted notice content), then the **R8-6…R8-20** behavioral-minor / test-strength / hygiene batch. Re-review the changed surface afterwards.

**Trend across rounds**: this is the eighth consecutive round to find fresh gaps. Round 7's own ship signal — "if round 8 converges to hygiene-only findings with no fresh behavioral defect, that is the signal this feature is actually ready to ship" — was **not** met: R8-1 is a fresh, user-visible AC-10 defect inside round 7's own R7-6 fix, and R8-3/R8-4 show two of round 7's own mechanization/regression additions (the NFR-isolation flag, R7-8's test) don't do what they claim. Positive signal: no architecture-boundary violation, no concurrency defect, and no security issue has been found in any of the last four rounds, and 10 of round 7's 17 findings were confirmed cleanly resolved with no residual. If round 9 converges to hygiene-only findings with no fresh behavioral defect and no mechanization gap in a guard the feature itself added, that is the signal this feature is ready to ship.
