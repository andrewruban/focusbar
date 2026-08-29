# Review — settings-presets — 2026-08-25 (round 12)

**Verdict: CHANGES REQUESTED**

| | |
|---|---|
| Scope | `git diff 70b784c..HEAD` on `sdd/settings-presets` — re-review of round 11's fix commit `61f3243` against `_review/review-2026-08-25-round3.md` (round 11, R11-1…R11-14) |
| Diff stat | 86 files, whole feature (`70b784c..HEAD`), 11,047 insertions |
| Reviewers | three clean-context `sdd:reviewer` passes (opus, effort high, run in parallel, whole-feature diff, independent of each other and instructed to treat `61f3243` as highest-risk since it was authored by the same context that ran round 11's review): (1) stage-1 §4 US + §5 AC end-to-end traceability by mutation/probe testing; (2) stage-2 quality/conventions/boundaries/error-handling/security/mechanization-honesty; (3) test adequacy (decorative tests, untested production seams, NFR assertion honesty, test isolation) |
| Baseline read | `spec.md` (§4, §5, §6, §8), `sad.md` (§5, §6, §8, §10, §11, `target_surfaces`), all three Accepted `adr/`, `data-model.md`, `migrations/`, `test-plan.md`, `tasks.json`, `tasks/tracker.md`, all `tasks/T*.md`, `CONTEXT.md`, `docs/features/timer-core/contracts/public-api.md`, `CLAUDE.md`, `Makefile`, `.github/workflows/ci.yml`, `docs/user-guide/presets.md`, all eleven prior `_review/` records |
| Gate | `make vet` → clean; `make test` → **green**, re-run independently by this pass and by all three reviewers (in scratch clones): FocusCore 88/88, FocusData 40/40, app bundle `xcodebuild test` — TEST SUCCEEDED |
| Prior-round findings | Of round 11's 14 findings, 10 verified genuinely **RESOLVED** (R11-2, R11-3, R11-4-partial, R11-7…R11-12, R11-14); **R11-1 (AC-12 guard) and R11-6/R11-5 (`NoticeBannerView` render-site) are NOT RESOLVED** — round 11's simplification of the guard closed the spelling-enumeration axis but left two other bypass axes open, and the `NoticeBannerView` fix added a tautological test instead of the render-site assertion its own resolution called for |

## Trace summary

All 8 §4 user stories still reach ≥1 AC and a §6 flow; all 14 §5 ACs still reach a task, production code, and at least one test spanning `desktop-app`. No architecture-boundary violation, no concurrency defect, and no security issue found by any reviewer. R11-2's timeout-counter removal and R11-3's sign-check reorder — the two places round 11 deliberately *simplified* rather than patched — both held up under extensive re-probing (a ~50-input sweep of the threshold validator, and a repo-wide grep confirming zero production readers of the write-failure counter).

Against that, round 12 found:

**AC-12's guard, bypassed for a sixth consecutive round, this time via two independent mechanisms neither of which is a "spelling."** Round 11 redesigned the guard from spelling enumeration to a token-scope scan, closing that axis — but two reviewers independently found the scan itself has two remaining gaps: it counts matching *lines*, not occurrences (`grep -Ec`), so a second construction appended to an already-matching in-zone line is invisible; and it is hardcoded to scan exactly one file (`FocusBarApp.swift`), so a second container built in a new file entirely — never mentioned in the scanned file at all — passes untouched. Both were mutation-proven end-to-end: guard exits 0, whole `make test` exits 0, with a genuinely second physical store on disk.

**`NoticeBannerView`'s render-site gap — the exact finding R11-6 was raised to close — was not closed.** All three reviewers independently mutated `body`'s `Text`/`Button` content to placeholders and watched the gate stay green. The new test (`displayTextRoutesThroughTheSameFunctionBodyWouldUse`) compares `displayText` against its own definition (`Self.text(for: notice)`) — a tautology that cannot fail under any mutation. Test-adequacy went further and validated a working fix: hosting the view and reading `NSHostingView.fittingSize.width` discriminates all eight notice kinds (264–649pt of real content, collapsing to a fixed 66.0pt when blanked). Stage-1 found the identical gap on two more properties in `SettingsView` — `timingNoteTexts` and `restoredDifferencesText` — neither of which has ever had its rendered content checked, only its computed value.

**Three more findings, one a genuine correctness bug:**
- Test-adequacy found R11-4's placeholder assertion is set-based (`isSuperset(of:)`), so exchanging which field gets which label passes since the *set* of four placeholders is unchanged — only a blank is caught, not a swap.
- Stage-1 found a genuinely new bug: `RhythmDurationValidator.validate` checks `minutes > 0` on the typed *minutes*, but `Duration.seconds(minutes * 60)` underflows to `.zero` for a subnormal input (e.g. `"5e-324"`) — the value is accepted, staged, and stored, then rejected as `.corruptedSettings` on the very next launch, showing the Engineer a false corruption notice for a value the app itself let through.
- Stage-2 and test-adequacy both found `windowBecomesKeyOnShow`'s `isKeyWindow` assertion is cross-suite order-dependent — it fails when run alone or as the whole file in isolation, passing only because an earlier suite in a full run happens to have already activated the process.

**The remaining findings are documentation/hygiene**: `sad.md` §11 and `T14`'s DoD still describe the *deleted* round-10 spelling-enumeration mechanism rather than round 11's redesign; `data-model.md` still asserts AC-04's "no upper bound" unqualified (R11-13 amended only `spec.md`); the guard's hardcoded `inside == 5` produces a confusing, remedy-free error on an ordinary refactor and can itself be fooled by a brace inside a string literal; `activateApp`'s production default is exercised by nothing directly; four citations mix up which finding (R11-5 vs R11-6) covers which fix; and HTML entities (`&gt;`) leaked into a Swift doc comment.

## Findings

### Group 1 — AC-12 guard, two independent live bypasses (major)

- **[R12-1] major, corroborated by 2 of 3 reviewers — the guard counts matching lines, not occurrences; a second construction on an already-matching in-zone line is invisible.** `Makefile` (`check-single-settings-container`'s `inside=$$(... | grep -Ec '\bModelContainer\b')` check). Mutation-proven: a second, genuinely separate `ModelContainer` construction appended to the existing `let fallback = try ModelContainer(` line keeps `inside == 5`; guard exits 0, `make test` exits 0. Fix: switch to occurrence counting (`grep -Eo '\bModelContainer\b' | wc -l`) on both the whole-file and in-zone sides.
- **[R12-2] major, found by test-adequacy — the scan is hardcoded to one file; a second container built in a new file is invisible.** `Makefile` (`f=App/FocusBar/FocusBarApp.swift`). Mutation-proven: a second container built in a new file (`App/FocusBar/SecondContainerFactory.swift`) and wired at the one reachable production call site passes the guard and the whole gate green, with a genuinely second on-disk store. Fix: scan every `.swift` file under `App/FocusBar` for the token outside the allowed zone, not one hardcoded filename.

### Group 2 — render-site gap, the R11-6 finding reopened (major)

- **[R12-3] major, triple-corroborated — `NoticeBannerView`'s copy is still unchecked at its render site; the new test is a tautology.** `App/FocusBar/Popover/NoticeBannerView.swift` (`body`), `App/FocusBarTests/SessionPersistenceNoticeTests.swift` (`displayTextRoutesThroughTheSameFunctionBodyWouldUse`, `dismissButtonTitleStatesItsAction`). `displayText` is *defined* as `Self.text(for: notice)`, so the test compares an expression to its own definition. Mutation-proven: swapping `body`'s `Text`/`Button` arguments to placeholders leaves the gate green. Fix: parameterized test over `PendingNotice.allCases` hosting the view and asserting `NSHostingView.fittingSize.width` is distinct per notice — validated working by test-adequacy (real widths 264–649pt, collapsing to 66.0pt when blanked).
- **[R12-4] major, found by stage-1 — the identical gap covers `SettingsView.timingNoteTexts` and `restoredDifferencesText`.** Mutation-proven: both `Text` call sites in `body` swap to placeholders with the gate green. Fix: the same `fittingSize`-based technique.

### Group 3 — one real bug, two test-strength gaps (major/minor)

- **[R12-5] major, found by stage-1 — a subnormal duration input underflows to `.zero`, is accepted, then rejected as corrupted on the next launch.** `App/FocusBar/Settings/RhythmValidation.swift` (`RhythmDurationValidator.validate(_ text:)`). Probe-proven: `validate("5e-324")` returns `.valid(.seconds(0))`; the read-back validator (`validate(_ duration:)`) then rejects `.zero`, so the Engineer sees a false `.corruptedSettings` notice for a value the write path itself accepted. Violates AC-03. Fix: validate the converted `Duration`, not just the raw minutes double.
- **[R12-6] minor, found by test-adequacy — R11-4's placeholder assertion is set-based; a field-label swap passes.** `App/FocusBarTests/SettingsViewTests.swift` (`fieldLabelsRenderAsThePlaceholderOnTheRealHostedTextFields`). Fix: assert positionally (pair each found `NSTextField` with its expected label/value), not via `isSuperset(of:)`.
- **[R12-7] minor, corroborated by 2 of 3 reviewers — `windowBecomesKeyOnShow`'s `isKeyWindow` assertion is cross-suite order-dependent.** `App/FocusBarTests/SettingsWindowControllerTests.swift`. Fails when the file/suite runs alone; passes only via an earlier suite's activation in a full run. Fix: make activation deterministic within the test (spin the run loop, or assert via the `activateApp` seam alone rather than `isKeyWindow`).

### Group 4 — documentation/hygiene (minor)

- **[R12-8] minor — `sad.md` §11 and `T14-wire-composition-root.md` still describe the deleted round-10 spelling-enumeration mechanism.** Fix: rewrite to describe the round-11 token-scope scan and its actual residuals.
- **[R12-9] minor — `data-model.md` still claims AC-04 has "no upper bound" unqualified; R11-13 amended only `spec.md`.** Fix: add the same ceiling/whole-number clause.
- **[R12-10] minor — the guard's hardcoded `inside == 5` produces a confusing, remedy-free error on an ordinary refactor and can be fooled by a brace inside a string literal.** Fix: derive the expected count structurally or name the remedy in the error message; note the string-literal-brace limitation.
- **[R12-11] minor — `activateApp`'s production default isn't recorded as exercised by nothing directly.** Fix: record the residual in place, matching the B3/B4 precedent.
- **[R12-12] minor — four citations swap R11-5 and R11-6's labels; one "below" positional citation is wrong (violates CLAUDE.md's cite-by-symbol rule).** Fix: correct all five.
- **[R12-13] minor — HTML entities (`&gt;`) leaked into a Swift doc comment.** `App/FocusBar/Settings/RhythmValidation.swift`. Fix: replace with the literal `>=`.

## Resolution

All findings (R12-1…R12-13), decided by the acting engineer given the user's "proceed" instruction after declining the interactive question round → **fix now**, matching the recommended option on each cluster:

- **AC-12 guard (R12-1, R12-2)** — close both mechanisms this round: occurrence counting + multi-file scan.
- **Render-site gap (R12-3, R12-4)** — fix all three properties with the validated `fittingSize`-based technique.
- **Bugs + test order (R12-5, R12-6, R12-7)** — fix all three.
- **Doc/hygiene batch (R12-8…R12-13)** — fix now.

None deferred, none dismissed.

## Gate

**CHANGES REQUESTED** — the findings above return to `implement`, prioritizing **R12-1/R12-2** (a guard bypassed six consecutive rounds, this time via two mechanisms neither of which is a spelling variant), **R12-3/R12-4** (the render-site gap round 11 was explicitly asked to close and didn't), **R12-5** (the one genuine user-facing correctness bug this round), then **R12-6/R12-7** and the hygiene batch. Re-review the changed surface afterwards.

**Trend across rounds**: this is the twelfth consecutive round to find fresh gaps. Round 11's two simplifications (removing the timeout-reconciliation flag, redesigning the AC-12 guard) were half right: the removal held completely; the redesign closed one axis (spelling) while leaving two more open (counting granularity, file scope) — suggesting the guard's fundamental shape (a grep/awk text scan with a fixed target) is close to its ceiling as a mechanization strategy. Positive signal: no architecture-boundary, concurrency, or security issue found in seven consecutive rounds; R11-2 and R11-3 both verified genuinely resolved under heavy re-probing; the app bundle ran repeatedly with zero flakiness; all ten benchmark-directory leak sites confirmed still clean. **Ship signal restated for round 13**: hygiene-only findings, with no fresh behavioral defect, and — given this round's two independent AC-12 bypasses — specific attention to whether the guard has reached the point where a structural (SwiftSyntax-based) check would cost less than the seventh round of text-scan patching.
