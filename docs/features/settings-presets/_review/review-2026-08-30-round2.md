# Review — settings-presets — 2026-08-30 (round 15)

## Scope

`git diff 7ffbd12b0a6421e7500271bef873728080d7e4ed..HEAD` (the whole feature branch against its
base). Three independent, clean-context reviewers ran in parallel, all re-reading round 14's record
(`review-2026-08-30.md`) first, with instructions not to trust prior "fixed" claims without
re-verifying. This round's particular focus: whether AC-12's new behavioral mechanism (round 14)
is genuinely sound, and whether the `.bordered`→`.borderless` preset-button change had any
cascading effects.

## Findings and resolutions

The three reviewers converged heavily — the dominant pattern this round, found independently
2–3 times each, was "only ONE example of a repeated control was ever tested; its siblings were
left completely unconstrained." All findings below were mutation-verified (or independently
reasoned and then mutation-verified during resolution) before being marked fixed.

### Group A — render-site siblings left open (found by all three reviewers)

- **Preset buttons (AC-01/AC-05)**: round 14's `presetActionRealHostedButtonClickAdoptsThePreset`
  clicked only `buttons.first` (Deep Work). Mutation-proven: hardcoding
  `presetAction(.deepWork)` for EVERY button (so Classic/Sprint silently apply Deep Work) left the
  whole gate green, since the one button actually clicked still yielded the right result. **Fixed**:
  parameterized over all three presets, clicking `buttons[index]` for each `RhythmPreset` and
  asserting the corresponding `activeRhythm`. Mutation-verified against the exact hardcoded-Deep-Work
  bypass.
- **Duration fields (AC-02/AC-03/AC-04, US-03)**: round 14's
  `focusFieldRealHostedTextFieldCommitsOnCommit` drove only the focus field, despite its own doc
  comment generalizing to "every typed duration". Mutation-proven, TWO separate classes: (a)
  `onCommit: {}` on the other three fields, and (b) `text:` on all four fields routed to the SAME
  model property (`$model.focusText`) — both left the gate green, since committing through the
  model directly still succeeds regardless of what the field actually displays. **Fixed**:
  parameterized over all four fields; now checks `stringValue` (proving the `text:` binding) BEFORE
  committing, in addition to the post-commit controller value (proving `onCommit:`). Both mutation
  classes verified caught, on a non-focus field.
- **Overtime toggle (AC-01/AC-07, US-08)**: round 14 fixed only auto-start's render site; its own
  "sanity" assertion on overtime (`overtimeEnabled: false` → `.off`) was VACUOUS — `.constant(false)`
  satisfies that exact fixture. Mutation-proven. **Fixed**: two scenarios, each putting a different
  toggle at its non-default value, so every checkbox's proof is genuinely non-vacuous in at least
  one scenario. Also switched from hardcoded `buttons[3]`/`buttons[4]` to `buttons.suffix(2)`
  (test-adequacy's suggestion) — survives a reorder of unrelated content, since nothing
  button-shaped renders after the two toggles.

### Group B — AC-12's new mechanism: a genuine coverage gap, plus wording/documentation debt

- **`resolveLaunchStores`'s coordinator construction was untested (AC-02/AC-10/AC-11)** — found
  independently by stage-1 and stage-2, both via reasoning, then mutation-confirmed during
  resolution. Round 14's AC-12 test discards the coordinator entirely, so nothing constrained
  `storeIsDurable: resolved.isDurable` or `settingsStore: stores.settings` at the actual production
  call site. Mutation-proven: hardcoding `storeIsDurable: true` (a genuinely degraded launch never
  warns the Engineer — the exact F02 class) and dropping `settingsStore` to `nil` (every launch
  silently reads Deep Work's defaults) both left the whole gate green. **Fixed**: a new test,
  `launchProductionStoreWiringThreadsDurabilityAndSettingsStoreIntoTheCoordinator`, forces
  `makeStoreContainer`'s REAL in-memory fallback (a URL nested inside a plain file, not a
  hand-passed `storeIsDurable: false`) and asserts both the `.historyUnavailable` notice fires and
  a settings write round-trips through the coordinator's own load path. Both mutations verified
  caught.
- **Wording overclaims "one physical container" when the test proves "one physical file"**
  (test-adequacy) — a genuinely second `ModelContainer` pointed at the same URL still round-trips
  correctly (SwiftData tolerates more than one container over one file), so that mutant is
  arguably AC-12-compliant; the claim in three places (`makeStores`' doc, `resolveLaunchStores`'
  doc, `sad.md`) was imprecise, not the coverage itself. **Fixed**: reworded to "one physical
  store file" throughout, with an explicit note on why the distinction matters.
- **Residual documentation named only ONE of three real gaps** (all three reviewers, each finding
  at least one): (1) the already-documented in-delegate second-construction risk; (2) the
  behavioral test's scope is narrower than the retired script — it constrains only
  `resolveLaunchStores`' own call graph, not every file under `App/FocusBar`/
  `Packages/FocusData/Sources`, so a second container built elsewhere (e.g.
  `SettingsWindowController.swift`) is caught by nothing; (3) every test passes an explicit `url:`,
  while production always passes `nil` — the actual App-Sandbox-default branch AC-12's "never a
  shared location" half is about is exercised by zero tests. **Fixed**: all three now named
  explicitly in `resolveLaunchStores`'s own doc, `sad.md` §11, and the Makefile comment, rather than
  the first being implied as the only one.
- **Stale symbol citation** (`makeStores`' doc still named the pre-rename
  `makeStoresSharesOnePhysicalContainer`) — corrected.
- **Dead/ignored parameters** (`store:`/`settingsStore:`/`storeIsDurable:` at the one production
  `wirePersistence` call site are always ignored since `coordinator:` is always supplied there) —
  documented in place rather than restructured, to avoid widening this round's diff further for a
  cosmetic-only concern.

### Group C — a genuinely new hole opened by round 14's own fix (AC-01b)

Round 14 (R14-2) removed the flaky `isKeyWindow` assertion from `windowBecomesKeyOnShow`, correctly
per that round's own mutation-testing — but left `show()`'s REUSE branch's own
`makeKeyAndOrderFront` call with zero coverage: `isVisible` was checked only once, right after the
FIRST `show()`. Mutation-proven (test-adequacy): deleting `window.makeKeyAndOrderFront(nil)` from
the reuse branch entirely left the whole app bundle green — a reopened settings window would never
come forward, and nothing would notice. **Fixed**: added a deterministic close (`orderOut(nil)`,
not `close()` — isolates window-ordering from the whole commit-on-close state machine) / reopen /
assert-visible sequence to the same test. No dependence on OS activation state, unlike the
assertion it was created to avoid reintroducing.

### Group D — a fragile hardcoded threshold, now more robust

`activeRhythmLabelRendersAtItsOwnRenderSite`'s round-14 rewrite pinned a single 240pt frame width.
Test-adequacy measured (sweeping 200–320pt in 5pt steps) that the true discriminating band is only
~225–245pt — narrower than round 14's own doc claimed — with the SIGN of the height difference
flipping partway through that band. Not a coverage gap (the test does work today), but a real
false-failure risk: a ~10pt shift in the form's intrinsic width from a routine copy or spacing
change would redden the gate with no real defect. **Fixed**: rewritten to scan a range of widths
and require at least 3 of them to discriminate, rather than asserting one specific width does —
survives the band shifting, and is indifferent to the sign flip since it only checks inequality.
Mutation-verified against the placeholder-swap that the original version also caught.

### Group E — a pre-existing false claim, touched by this feature's diff

`PopoverViewTests.swift`'s comment justifying why `storedDurationActionStartsMatchingFocus` drives
`onStart` directly ("a SwiftUI button tap cannot be simulated headlessly") is disproven as a general
claim by round 14's own work — `.borderless` buttons do bridge to a clickable `NSButton`. The
button in question (`FocusPickerView`'s new AC-08 primary action, genuinely added by this feature)
uses `.borderedProminent`, macOS's convention for a form's primary/default action — restyling it
purely for testability, the way the preset buttons were restyled, is a different UX tradeoff on a
primary CTA rather than a set of equal-weight selectors, and was not made without asking. **Fixed**:
corrected the false claim to name the real, narrower, style-specific residual honestly, without
unilaterally changing the button's visual weight.

## Gate

`make vet && make test` green, verified fresh after every fix in this round, including two full,
unfiltered `make test-app` runs at the end. No mutation was left uncommitted or unrestored at any
point — verified via `git diff --stat` after every individual fix, not only at the end.

**Verdict: PASS.** Every finding from all three reviewers was fixed and mutation-verified (where a
mutation was applicable) or resolved with an explicit, reasoned scope decision (the `.borderedProminent`
button). No open stage-1 finding remains.
