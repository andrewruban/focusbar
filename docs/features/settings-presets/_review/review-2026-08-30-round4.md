# Review — settings-presets — 2026-08-30 (round 17)

## Scope

`git diff 7ffbd12b0a6421e7500271bef873728080d7e4ed..HEAD` (the whole feature branch against its
base). Three independent, clean-context reviewers ran in parallel, each explicitly told
`REVIEW_CLEAN` is a legitimate outcome. All three re-read the two most recent records
(`review-2026-08-30-round3.md` = round 16, `review-2026-08-30-round2.md` = round 15). Test-adequacy
was additionally warned about the concurrent-mutation contamination round 16 hit, and worked in an
isolated worktree rather than the shared tree as a result.

Note on process: the first dispatch of all three reviewers failed mid-run on a session usage limit
(unrelated to the codebase); redispatched and all three completed normally on retry.

## Findings and resolutions

### The most severe finding — a real, reachable crash (stage-2)

`FocusPickerView.FocusDurationValidator` (the popover's "Custom minutes" field) had NO overflow
ceiling at all, unlike this feature's own `RhythmDurationValidator` (the settings form's duration
fields), which added one specifically to fix the identical defect (F11/F22). Confirmed by
reproducing it: typing `"1e20"` and committing crashed the process outright —
`Fatal error: Overflow in multiplication` in `Duration.seconds(_:)`'s internal `Int64` conversion.
**Fixed**: `FocusDurationValidator.validate` now shares `RhythmDurationValidator`'s overflow ceiling
and message rather than duplicating a third copy of the constant. Two new tests
(`overflowingMinutesRejectedNotCrashed`, `atOrPastTheCeilingIsRejectedJustBelowIsAccepted`) mirror
`RhythmValidationTests`' own precedent. The crash was reproduced directly (guard removed, full
suite run) to confirm the fix is load-bearing, not merely plausible — the fatal error was captured
in the test log before the guard was restored.

### Group A — the launch delegate's Task-tail retention was untested (test-adequacy)

`applicationDidFinishLaunching`'s Task tail made four SEPARATE assignments from `wirePersistence` +
`installAppMenu`'s results. Mutation-proven, coverage-confirmed (`xccov` measured 0% on that
closure): dropping the last two (`settingsWindowController`, `settingsMenuTarget`) while keeping
the first two left the whole gate green — silently reintroducing F12 (a ⌘Q during an in-flight
settings commit no longer waits, since `handleShouldTerminate` derives `awaitingSettingsCommit`
from `nil`) and breaking the ⌘, command (an `NSMenuItem`'s `target` is not itself a strong
reference). **Fixed structurally, not just tested**: `AppComposition.completeLaunchWiring` now
bundles `wirePersistence` + `installAppMenu` into ONE call returning ONE `LaunchTail` struct;
`AppDelegate` now has ONE `launchTail` property instead of four separate ones, closing the "assign
three of four" bug class the way it's closed everywhere else in this file (`resolveLaunchStores`,
`wirePersistence`, `installAppMenu`, `handleShouldTerminate` all follow the same pattern). A new
test, `completeLaunchWiringMenuTargetOpensTheSameWindowController`, calls the exact function and
proves the returned menu target opens THIS launch's window controller — mutation-verified against
a decoy/detached window controller.

### Group B — the STAGED variant of AC-06's five-way condition repeated round 16's exact defect (stage-1)

`hasPendingSegmentRhythmChange(against:)` (the settings window's live-preview variant) had the same
"3 of 5 disjuncts unconstrained" shape round 16 fixed on the COMMITTED variant. Mutation-confirmed:
deleting the `longBreakDuration`/`focusesBeforeLongBreak`/`overtimeEnabled` disjuncts together left
the whole app bundle green, since every existing caller drives only `focusDuration` or
`shortBreakDuration`. With a focus running, an Engineer editing Long break, the threshold, or
Overtime in the OPEN settings window got no live-preview note at all — exactly the gap this
method's own doc says it exists to close. **Fixed**: a parameterized sibling test reusing
`SessionRhythmField`'s existing baseline/changed machinery unchanged. Mutation-verified: removing
the same three disjuncts fails exactly those three cases.

### Group C — a real architectural landmine in notice degradation (stage-2)

`PendingNotice` grew to eight cases; only four are durably backed by `SessionStore` (the other four
are memory-only by design, ADR-0005). `queueNotice` always attempted `store.setNoticePending` and
treated its non-throwing return as proof of durability — for the four memory-only cases, that
method is a documented no-op, so `queueNotice` would have called `undurableNotices.remove(notice)`
on a write that persisted nothing, silently erasing the in-memory record of a notice
`markStoreNotDurable()` (or a future caller) had inserted. Not reachable through any call site
today (confirmed: `queueNotice` is only ever called with the two durable kinds), but a real
landmine for the next author. **Fixed at the root**: added `PendingNotice.isDurable` (in
`FocusCore`, exhaustively switched, mutation-verified) as the one place this classification lives;
`queueNotice` checks it before ever attempting the write; `SessionStore.setNoticePending`'s own
no-op guard now reads `!notice.isDurable` instead of independently re-enumerating the same four
cases a third time. The port's own doc comment (`SessionStoring.setNoticePending`), which still
said "one of the four" with eight cases now existing, corrected alongside it.

### Group D — documentation staleness and a contradiction (stage-2)

- A stale symbol citation this session's OWN round 16 introduced (`SessionController.mvpDefaults` —
  no such symbol; it's `AppSettings.mvpDefaults`) — corrected.
- `ViewTreeSearch.swift`'s shared helper doc claimed "exactly one [button] in each of this suite's
  hosted contents" — false since round 14's `.borderless` preset buttons started bridging too, and
  used by multiple suites, not one. Corrected.
- `SettingsViewTests.swift` claimed, present-tense, that `SettingsWindowControllerTests` "hosts
  `AnyView(EmptyView())` throughout" — false since round 3's H13 fix. Corrected to the historical
  claim it was actually making.

### Group E — three genuinely investigated, honestly documented residuals

Rather than leave gaps silently assumed-closed OR chase fragile fixes, each of these was actively
probed with real measurements before being recorded as an open residual:

- **Toggle write-direction and label-pairing** (stage-1 + test-adequacy): both `performClick(nil)`
  and the `state =`/`sendAction` pair that closed the analogous text-field gap were tried against
  the real hosted checkboxes and confirmed NOT to propagate. A label-swap mutation (bindings
  unchanged, only which text decorates which row swapped) was also tried against unconstrained
  width and measured byte-identical (273.0 either way) — neither toggle row is ever the form's
  widest content. All three negative results recorded in place of the residual's previous, vaguer
  wording.
- **Duration field labels and preset button titles** (test-adequacy): the always-visible label text
  beside each duration field, and each preset button's own title, are proven by nothing — only
  their PLACEHOLDER/ACTION halves are tested. Investigated properly: unconstrained width
  discriminates only the widest label; a width-constrained wrap comparison (160pt) DOES measurably
  discriminate all four fields (24–56pt deltas, measured), but closing it maintainably would need
  either a fragile hardcoded height (the exact `wrapThreshold` brittleness rounds 15/16 already
  worked to avoid) or a large duplicated reference view (the fragility round 15 already flagged for
  a much smaller view). Deferred with the measurements recorded, not silently assumed closed.
- **Duration field error positional pairing** (stage-1): confirmed genuinely unclosable by any
  layout technique — `shortBreakError` and `longBreakError` render the byte-identical message
  string, so no width/height comparison could ever distinguish which field it's attached to.

### Group F — smaller fixes

- Consolidated `SettingsFormModel.minutesText`/`FocusPickerView.minutesLabel`, a byte-identical
  formatter duplicated across two files rendering the same stored focus duration on two surfaces,
  into `RhythmDurationValidator.minutesText` — the exact drift class F22 was raised for.
- Added a one-time non-nil sanity check to the settings-load latency benchmark, which previously
  could pass while measuring a degenerate `nil`-returning load path.
- Hardened `SessionRhythmField.baseline`'s own claim (that it matches what `start()` latches) with
  a direct test, rather than resting on a neighboring test's coincidental agreement.

## Gate

`make vet && make test` green, verified fresh after every fix in this round, including two full,
unfiltered `make test-app` runs at the end. `git diff --stat` confirmed empty on every production
file after each individual mutation was restored.

**Verdict: PASS.** Every finding from all three reviewers was fixed, mutation-verified where
applicable, or investigated and honestly documented as an open residual with the specific
techniques tried and their measured results. No open stage-1 finding remains.
