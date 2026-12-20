# Review — settings-presets — 2026-08-30 (round 16)

## Scope

`git diff 7ffbd12b0a6421e7500271bef873728080d7e4ed..HEAD` (the whole feature branch against its
base). Three independent, clean-context reviewers ran in parallel, each explicitly told that
`REVIEW_CLEAN` was a legitimate outcome and not to manufacture findings — fifteen consecutive
rounds of findings is not evidence that a sixteenth must also find something. All three re-read
the two most recent records (`review-2026-08-30-round2.md` = round 15, `review-2026-08-30.md` =
round 14) with instructions not to trust prior "fixed" claims without re-verifying.

Note on process: all three reviewers' first dispatch failed mid-run on a session usage limit
(unrelated to the codebase); redispatched and all three completed normally on retry.

## Findings and resolutions

All three reviewers converged on the same critical finding, each independently, each via mutation
testing. Every finding below was mutation-verified (or independently reasoned and then
mutation-verified during resolution) before being marked fixed.

### The dominant finding — round 15's own preset-button fix had a vacuous case

**All three reviewers independently found and mutation-confirmed**: round 15 parameterized
`presetActionRealHostedButtonClickAdoptsThePreset` over all three presets to fix "only the first
button is tested" — but the fixture, `makeStoredRhythm()`, is EXACTLY Classic's four numbers. For
`target == .classic`, the assertion `activeRhythm == .preset(.classic)` already held BEFORE the
click ever ran. Mutation: `Button(preset.displayName, action: preset == .classic ? {} :
presetAction(preset))` — the Classic button becomes a silent no-op — passed all three parameterized
cases. **Fixed**: the starting rhythm now always differs from whichever preset that iteration
targets (`target == .deepWork ? .sprint : .deepWork`), with an explicit pre-click sanity assertion
(`activeRhythm != .preset(target)`) so this specific vacuity cannot silently return. Mutation-verified.

### Group A — the write direction of the `text:` binding was entirely unconstrained

**CONFIRMED by test-adequacy**, independently reasoned by stage-1: round 15's
`rhythmFieldRealHostedTextFieldDisplaysAndCommits` sets the model directly
(`field.apply(field.testText, to: model)`) then checks `stringValue` and commits — proving the
READ direction (model → field) and `onCommit:`, but never that typing INTO the real field reaches
the model at all. Mutation: `TextField(label, text: Binding(get: { text.wrappedValue }, set: { _ in
}), onCommit: onCommit)` — a read-only binding — left all 345 tests in the app bundle green, since
every check sets the model programmatically first. **Fixed**: added a second phase to the same
test, setting `target.stringValue` directly and calling
`target.delegate?.controlTextDidChange?(...)` — the actual AppKit callback a genuine keystroke
triggers, verified load-bearing (plain `stringValue =` alone does not propagate) — then committing
and asserting the controller reflects the NEW value. Mutation-verified on all four fields.

### Group B — AC-03's inline error was proven for only 2 of 4 fields

**CONFIRMED by test-adequacy, independently found by stage-1**: `shortBreakError`/`longBreakError`
(`SettingsFormModel.commitShortBreakText`/`commitLongBreakText`'s `.invalid` branches) were
asserted by zero tests anywhere in the repo. Mutation: `case .invalid: shortBreakError = nil` — the
Engineer's invalid Short break entry silently refuses with no message — left the whole app bundle
green. **Fixed**: a new parameterized test, `rhythmFieldInvalidCommitSurfacesItsOwnError`, covering
all four fields (the two duration validators share one message; threshold has its own), checking
both the model's own per-field error property and that the render site actually grows. Mutation-verified
on shortBreak specifically (both the message and the height check caught it).

### Group C — AC-06's five-way OR was genuinely isolated for only 2 of 5 fields, and the one test naming the other two was itself confounded

**Found by stage-1, confirmed during resolution**: `committingThresholdOrOvertimeFlagsNextSegment`
committed `makeCommitted(focusesBeforeLongBreak: 4, overtimeEnabled: false)` — but `makeCommitted`'s
OWN defaults for `focusDuration`/`shortBreakDuration`/`longBreakDuration` all differ from what the
started segment actually latched via `mvpDefaults`, and `focusesBeforeLongBreak: 4` is IDENTICAL to
`mvpDefaults`' own value. The test's pass was fully explained by the focus/short-break/long-break
disjuncts; the threshold field never genuinely changed. Deleting both the `focusesBeforeLongBreak`
and `overtimeEnabled` disjuncts from `hasPendingSegmentRhythmChange`'s OR expression left the whole
gate green. **Fixed**: replaced with a parameterized test isolating each of the five fields
individually against a baseline matching exactly what the started segment latched — a pass can
only be explained by that one field's own disjunct. Mutation-verified: removing the threshold and
overtime disjuncts together now fails exactly those two cases.

### Group D — documentation staleness (all stage-2, direct inspection)

- **`AppSettings.mvpDefaults`'s doc was falsified by this very feature**: "Settings
  editing/persistence is a later feature" — it is this feature, already shipped in this diff. All
  five non-focus fields are now Engineer-editable and persisted; `mvpDefaults` is the never-normally-
  reached fallback, not the production rhythm. Corrected.
- **`flushBeforeExit`'s termination argument rested on a condition this feature removed**: point 1
  of its two-part bound was stated as "CONDITIONAL on `autoStartEnabled: false`" as though every
  launch had it off (true when it was a fixed MVP default). Auto-start is now Engineer-settable and
  persisted — for any Engineer with it on, point 1 provides no bound at all, and point 2
  (`terminateFlushTimeout`) is the SOLE bound, not merely a backstop "not normally needed" as the
  prior wording implied. Corrected on both sides of the argument.
- **A stale line-number citation**, found independently by both stage-1 and stage-2 (CLAUDE.md's
  "cite by symbol, not line number" rule): `CompositionPersistenceTests.swift`'s doc cited
  `FocusBarApp.swift:414-417` for `resolveLaunchStores`' `makePersistence` call; those lines are
  inside a doc comment, not the call. Corrected to cite by symbol.
- **Two test files contradicted each other** about whether a Return-commit can be simulated
  headlessly: `SettingsWindowControllerTests.swift` still carried the pre-round-15 claim
  ("cannot be simulated headlessly") that `SettingsViewTests.swift`'s own doc comment, two rounds
  ago, already established is false in general (only style-specific to `.bordered`/`.borderedProminent`
  controls). Corrected to stop contradicting the sibling file.
- **The AC-08 primary-action test overclaimed "re-drives the exact call"**: the real button action
  is `model.startQuickPick(storedFocusDuration) { onStart($0, model.titleOrNil) }`, not a bare
  `onStart` call — the test skips `startQuickPick`'s error-clearing behavior and `titleOrNil`
  entirely. Corrected to name what is and isn't covered.

### Group E — a thin robustness margin (test-adequacy)

`activeRhythmLabelRendersAtItsOwnRenderSite`'s round-15 range-scan (`>= 3` of widths sampled every
5pt) measured exactly 5 discriminating widths in the real ~20pt band — robust to the band
*shifting*, not to it *narrowing* by ~15pt, which would already drop below the threshold. **Fixed**:
tightened the scan step from 5pt to 1pt, giving the same `>= 3` threshold a genuine order-of-magnitude
margin (~20 discriminating samples instead of ~5) at negligible added cost.

## Gate

`make vet && make test` green, verified fresh after every fix in this round, including two full,
unfiltered `make test-app` runs at the end. `git diff --stat` confirmed empty on every production
file after each individual mutation was restored, not only at the end.

**Verdict: PASS.** Every finding from all three reviewers was fixed and mutation-verified. No open
stage-1 finding remains.
