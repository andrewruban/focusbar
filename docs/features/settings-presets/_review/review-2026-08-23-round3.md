# Review — settings-presets — 2026-08-23 (round 5)

**Verdict: CHANGES REQUESTED**

| | |
|---|---|
| Scope | `git diff 70b784c..HEAD` on `sdd/settings-presets` — re-review of the eight fix commits `00a1358`, `b40fb49`, `a52bb12`, `b26ef31`, `1793e73`, `9625022`, `2ed9ee8`, `0d3d757` against the prior record, `_review/review-2026-08-23-round2.md` (round 4, F1–F24) |
| Diff stat | 73 files, +8015 / −61 (whole feature, `70b784c..HEAD`); the eight fix commits touch `App/FocusBar`, `App/FocusBarTests`, `Packages/FocusData`, and every named artifact under `docs/features/settings-presets/` + `docs/user-guide/presets.md` |
| Reviewers | three clean-context `sdd:reviewer` passes (opus, effort high, run in parallel), each in its own throwaway `git clone` (never the user's tree): (1) F1–F9 fix verification by mutation + a targeted hunt for new regressions in the fix commits themselves; (2) F10–F24 fix verification by mutation/read + a full artifact-honesty sweep against CLAUDE.md's citation and measured-vs-asserted rules; (3) whole §4 US + §5 AC end-to-end trace by mutation testing, independent of the F-finding verification |
| Baseline read | `spec.md` (§4, §5, §6, §8), `sad.md` (§6, §8, §10, §11, frontmatter `target_surfaces`), all three Accepted `adr/`, `data-model.md`, `migrations/`, `test-plan.md`, `tasks.json`, `tasks/tracker.md`, all `tasks/T*.md`, `CONTEXT.md`, `docs/features/timer-core/contracts/public-api.md`, `CLAUDE.md`, `ROADMAP.md`, `docs/user-guide/presets.md`, all four prior `_review/` records |
| Gate | `make vet` → clean; `make test` → **green**: FocusCore 88/88, FocusData 37/37, app bundle `xcodebuild test` exit 0 — re-run independently by all three reviewers (in clones) and once more by this pass with corrected exit-code capture, not read from a claim |
| Prior-round findings | 24 of 24 (F1–F24) re-verified against the code: **19 RESOLVED**, **4 PARTIAL** (F2, F6, F15, F20 — each PARTIAL's residual is captured by a new finding below), **1 not separately re-verified** (F20's third instance found independently, see NEW-2) |

## Trace summary

Round 4's regression pattern repeated a **fifth** time. Nineteen of round 4's twenty-four findings
are genuinely closed: F1, F3, F4, F5, F7, F8, F9, F10, F11, F12, F13, F14, F16, F17, F18, F19, F21,
F22, F23, F24 are RESOLVED (F24 folds into this count as the 19th — twenty items total once F20's
two clean rows are counted separately from its one surviving row). F2, F6, F15, F20 are PARTIAL: the
agreed fix landed and is genuinely load-bearing on the scenario it was written for, but each left a
sibling gap of the same shape.

The two most serious new findings — found independently, one by reviewer 1 mutation-hunting the F1
fix and one by reviewer 2's artifact-honesty sweep of the F15 fix — are a **direct continuation of
round 4's own warning**: on a store that keeps failing, the settings window no longer traps the
Engineer (F1 is genuinely fixed), but a *second* edit made after the failure is shown now vanishes
silently — no write, no in-memory apply, no notice — and separately, when a session notice already
outranks the settings notice, the settings window can render *no* notice at all while a write just
failed. Both are reachable in the shipped code, not theoretical, and both violate explicit spec text
(AC-10, AC-11). This is the fifth consecutive round in which a round's own fix opened a fresh
stage-1 gap (round 2→3, 3→4, and now twice within round 4→5): F1→NEW-1(this round), H15→F1(round 4),
G1/G3→H1-H3(round 3).

Independently, reviewer 3's whole-chain trace found a **second, distinct class** of gap: seven
pieces of `SettingsView`'s and the composition root's actual UI (preset buttons, both toggles, the
active-preset label, the auto-start note's distinct wording, the reopened-after-commit note, the
⌘, menu item's target, and the popover's Settings button's connection to its action) can each be
broken with the whole gate green, because every test at that layer either drives the model directly
or only measures a rendered height. This is the same shape round 4 found three times over (F8, F9,
F14) — applied here to the seven places nobody generalized the fix to.

Verified clean and worth recording: `FocusCore` imports only `Foundation` (no AppKit/SwiftUI/
SwiftData); SwiftData stays inside `FocusData` and the app target; every store write still routes
through `SessionPersistenceCoordinator`; `docs/features/timer-core/contracts/public-api.md` is
byte-identical across the whole diff; ADR-0001/0002/0003's *decisions* are honoured (0003's column
*names* drifted — see NEW-3); `SessionPersistenceCoordinator.swift` is +183/−6 across the diff with
zero comment deletions; F22's overflow ceiling is now single-sourced rather than merely pinned; F18's
leak guard is empirically verified to catch a settings-only leak; F14's "hosts the real view" test is
now mutation-confirmed load-bearing; no new line-number citation was introduced anywhere in the diff
(the only `file:NN` citations are inside dated `_review/` records, which is the correct place for
them). The full §4 US + §5 AC trace (reviewer 3) found every user story reaching ≥1 AC and a §6 flow,
and every AC reaching a task and production code — the gaps found are at the test-adequacy layer, not
missing code or missing sequence coverage.

## Prior-round findings — verdicts

| # | Verdict | Note |
|---|---|---|
| F1 | **RESOLVED** | Probe against the real `AppComposition` wiring + both the persistently-throwing and the non-durable Given: the window closes, the failure counter is bounded, the first edit survives in memory. Mutation-confirmed (deleting the keep-open guard turns two tests red). |
| F2 | **PARTIAL** | The staged-note fix (per-field gating) is mutation-confirmed load-bearing. The *committed*-note comparison — a separate code path exercising the identical whole-struct-diff defect — was not touched. See **NEW-2** (renumbered from the reviewer's N2). |
| F3 | **RESOLVED** | Mutation-confirmed: reinstating the override exclusion on the `focusDuration` clause turns the regression test red; the unedited-reopen guard still passes. |
| F4 | **RESOLVED** | Mutation-confirmed: deleting the composition-root forwarding line turns the new seam test red. |
| F5 | **RESOLVED** | Mutation-confirmed: hardcoding any of the five previously-unguarded fields on `SettingsStore`'s update branch turns the new round-trip test red. |
| F6 | **PARTIAL** | Two of the three ways the popover→settings wiring could silently break are now caught. The third — the rendered button's action closure never proven to be the same instance as the composed `onOpenSettings` — is not. See **NEW-1a** (the reviewer 1 and reviewer 3 findings on this are the same underlying gap, merged below). |
| F7 | **RESOLVED** | Mutation-confirmed: a second in-memory `ModelContainer` for settings inside `makeStores` turns the structural test red. |
| F8 | **RESOLVED** | Mutation-confirmed: deleting the stored-duration button block turns the render test red. |
| F9 | **RESOLVED** | Mutation-confirmed: blanking the four seeded fields turns the new model test red. |
| F10 | **RESOLVED** | All six named artifacts synced; wording checked true against `SessionPersistenceCoordinator.loadSettingsAtLaunch`'s actual per-field fallback. Repo-wide grep for residual whole-rhythm wording outside `_review/` is empty. |
| F11 | **RESOLVED** | `test-plan.md`'s two rows now agree with `spec.md` / `sad.md` QG-3 on benchmark-only enforcement. |
| F12 | **RESOLVED** | The wrong doc comment and its dead flag are gone; the replacement states AppKit's actual `close()`/`performClose(_:)` distinction correctly. |
| F13 | **RESOLVED** | `isContinuationOfSameSegment` narrowed so `.paused↔.idle` no longer matches the continuation predicate — the comment's claim is now true of the code. |
| F14 | **RESOLVED** | Mutation-confirmed: replacing the hosted content with `EmptyView()` now turns the new content-responsiveness test red; the old decorative test is superseded. |
| F15 | **PARTIAL** | The settings-specific filter and the refresh-on-show hook both landed and are individually tested. But the filter reads the single *globally*-ranked notice, so a higher-priority session notice can make the settings window render nothing while a settings write just failed. See **NEW-1**. |
| F16 | **RESOLVED** | User guide names both entry points; every stated fact checked true against the current wiring and `Presets.swift`. |
| F17 | **RESOLVED** | The genuine AC-05/AC-01b tests exist and are non-tautological. |
| F18 | **RESOLVED** | Empirically verified in a clone: a settings-only leaked store is now caught by the extended entity scan. |
| F19 | **RESOLVED** | `tracker.md` now names T14's unrun manual check; the other DoD line is genuinely closed by a structural test. |
| F20 | **PARTIAL** | Two of three contradicted rows were struck; a third, identical-shape row survives. See **NEW-4**. |
| F21 | **RESOLVED** | Closed and cited to the actual symbol. |
| F22 | **RESOLVED** | Single-sourced (stronger than a pin) — the two literals cannot drift because there is only one left. |
| F23 | **RESOLVED** | The genuine mid-session preset-selection test exists and asserts both halves of the claim. |
| F24 | **RESOLVED** | AC-01 is now cross-tagged to US-08 in its heading. |

## Findings

### Stage 1 — AC compliance

- **[NEW-1] SEVERE — an edit made after the first close-attempt failure is silently discarded: no
  write, no in-memory apply, no notice.**
  `App/FocusBar/Settings/SettingsWindowController.swift` (`windowShouldClose`'s
  `if hasSurfacedCommitFailureSinceOpen { return true }`) against `FocusBarApp.swift` (`onCommit`'s
  `controller?.applyCommittedSettings(settings)`, which lives inside the same closure the discard
  path skips). Probe-verified: after the first failure is shown, a second, genuinely different edit
  (e.g. switching to a longer preset) never reaches `SessionController` — `writeAttempts` stays at 1
  and `lastAppliedSettings` still reflects the first edit, not the second. Reproduced identically on
  the non-durable Given. Violates **AC-11** ("the rhythm can still be edited, running in memory for
  that launch") — the code now satisfies AC-11 for the *first* edit after a failure and silently
  fails it for every edit after that, in the same still-open window. Also falsifies the doc comment
  `windowShouldClose` carries after F12's rewrite ("a fresh visit — and any edit made during it —
  gets its own first kept-open attempt"): an edit made during *this* visit, after the failure, gets
  no attempt. Introduced by `00a1358` (F1's fix). Mitigated but not closed: reopening the window and
  closing again does retry, so the edit is recoverable if the Engineer happens to do that — but
  nothing tells them to.

- **[NEW-1b] SEVERE — the settings-notice filter can silence the window entirely when a
  higher-ranked session notice is already pending, hiding a write failure completely.**
  `App/FocusBar/Settings/SettingsView.swift` (the `isSettingsRelated` filter on `pendingNotice`)
  against `SessionPersistenceCoordinator`'s `noticePriority` (`.unrestorableState` / `.writeFailure`
  rank above `.settingsWriteFailure`; `.historyUnavailable` ranks above `.corruptedSettings` /
  `.settingsUnreadable`). Probe-verified: with a session-level notice already durably pending and a
  settings write that then fails, `commitSettings` correctly declines to overwrite the
  higher-ranked `pendingNotice`, but the new filter — which inspects only that single globally-ranked
  value — then finds nothing settings-related to show. Rendered heights are identical with and
  without the settings failure: the window shows **nothing**, where before this round's fix it at
  least showed a (mis-worded, F15's original complaint) notice. `SettingsWindowController` then marks
  the failure as surfaced and the second close attempt proceeds silently — compounding **NEW-1**.
  Violates **AC-10** ("told, distinctly, that the rhythm could not be saved"). Also falsifies two
  doc-comment claims F12's pass just wrote: `windowShouldClose`'s "the notice surface now showing
  `.settingsWriteFailure`" and `hasSurfacedCommitFailureSinceOpen`'s "has already failed and shown
  `.settingsWriteFailure`" — neither is true when a session notice outranks it. Introduced by
  `0d3d757` (F15's fix). The single-notice case F15 was tested against still holds; the two-notices-
  pending case does not.

- **[NEW-1a] `SettingsView`'s and the composition root's seven interactive/visible surfaces can each
  be broken with the whole gate green — the model/controller and height-only tests at that layer
  cannot see which text renders or whether an action is actually wired.** One root cause, seven
  sites, all mutation-verified independently:
  - Preset buttons (`SettingsView.swift`, the row calling `model.selectPreset(preset)`): the closure
    body can be replaced with a no-op and the gate stays green — `SettingsControllerTests` and
    `SettingsViewTests` both drive `selectPreset` on the model, never the rendered button. AC-01,
    AC-05.
  - Both behavior toggles (`SettingsView.swift`, the overtime/auto-start `Binding` `get:`/`set:`
    pairs): neither direction is asserted — a mutation that always shows `false`/`true` regardless of
    state, and a separate mutation that discards every flip, both leave the gate green. AC-01, AC-02,
    US-08.
  - The active-preset/"Custom" label (`SettingsView.swift`, `activeRhythmLabel`): forcing it to always
    read "Custom" leaves the gate green — the structural test only reflects on `body`'s type, and the
    height tests can't distinguish one word from another. AC-01, AC-05.
  - AC-07's "worded distinctly" clause (`SettingsView.swift`, the auto-start note branch): the
    existing test only asserts the two note *constants* differ from each other, never which one
    renders in which branch — swapping the auto-start branch to render the next-*segment* wording
    (repeating AC-06's text instead of stating its own) leaves the gate green. AC-07.
  - The reopened-after-commit note (`SettingsView.swift`, the `hasPendingSegmentRhythmChange ||
    hasPendingAutoStartChange` OR at the render site): all three existing note tests drive only the
    *staged* predicate; deleting both committed-side disjuncts from the render — silently dropping
    AC-06's note on a reopen with nothing staged — leaves the gate green. AC-06, AC-07.
  - The ⌘, menu item's `target` assignment (`FocusBarApp.swift`, `makeAppMenu`): the existing test
    drives the target directly rather than asserting the menu item *routes* to it; deleting
    `settingsItem.target = target` leaves an item that — per `NSMenuItem` validation with a `nil`
    target in an `.accessory` app with no responder in the chain — would be silently disabled, and the
    gate stays green. AC-01b.
  - The popover's "Settings…" button's connection to its action (`PopoverView.swift` +
    `FocusBarApp.swift`'s second `setPopoverContent` swap): the structural test only compares heights
    against a `nil`-closure baseline (any non-nil closure passes), and the behavioral test invokes the
    composed `wiring.openSettingsAction` directly rather than the button the popover actually renders;
    replacing the button's real action with a decoy closure while leaving `openSettingsAction` intact
    leaves the whole app bundle green. Per the code's own comment this is AC-01b's *only* reachable
    entry point when FocusBar is not the frontmost app. AC-01b. (This merges what reviewer 1 flagged
    as a gap in F6's composition-root half and what reviewer 3 flagged as a gap in the popover-view
    half — they are the two ends of the same untested chain.)

  This repo already has the right pattern for exactly this problem: `PopoverView.focusPicker` exposes
  its interactive closure as a plain, directly-assertable property. None of the seven sites above
  follow it.

### Stage 1 — behavioral defects (not only test gaps)

- **[NEW-2] The committed-side timing note duplicates AC-09's restored-difference note for a field
  the Engineer never touched, once any commit happens.** `SessionController.swift`
  (`hasPendingSegmentRhythmChange`, the no-argument computed property that diffs `lastAppliedSettings`
  against `snapshot().latched` as a whole struct, gated by one `hasLiveCommitSinceSegmentStart`
  boolean), rendered via the OR in `SettingsView.swift`. F2's round-4 fix applied per-field gating
  only to the *staged* comparison; this sibling property still does a whole-struct diff. Probe-
  verified: in AC-09's Given (session restored across a rhythm change), committing an unrelated field
  (e.g. toggling only auto-start) flips `hasLiveCommitSinceSegmentStart` and the untouched, already-
  explained `focusDuration` difference is now reported a second time by this note, on top of AC-09's
  note. Violates **AC-06** / **AC-07** / **AC-09**.

- **[NEW-3] A staged edit that happens to equal a running one-shot override's current length raises
  no live note, even though the underlying stored rhythm genuinely changed.** `SessionController.swift`
  (`stagedAndPending`'s second clause, `stagedValue != latchedValue`). Example: stored Focus is 25
  min, the Engineer starts a 30-min one-shot override (AC-08), then edits stored Focus to 30. The
  edit is real — it will apply from the next segment — but because 30 equals what the override
  latched, the note is suppressed. Violates **AC-06** ("the change is stated as applying from the
  next segment"). Pre-existing in shape (round 3's gate already compared against `latched`), touched
  but not closed by F2/F3's fix.

### Stage 2 — quality, honesty, coverage completeness

- **[NEW-4] `sad.md` still lists a question `spec.md` closed two rounds ago — a third instance of the
  exact class F20 was raised to fix.** `sad.md` §11's "confirm the ROADMAP.md Month 3/4 amendment
  reads correctly | Open question | Resolve before `sdd:tasks`" row, against `spec.md` §8's matching
  row marked `[x] Confirmed (review round 2, G16)`. The two rows immediately above it in `sad.md` §11
  were correctly struck by the F20 fix; this one was missed.

- **[NEW-5] Accepted ADR-0003 documents the wrong column names/units for the schema it authorized.**
  `adr/0003-typed-columns-for-stored-settings.md`'s chosen option lists `focusMinutes`,
  `shortBreakMinutes`, `longBreakMinutes`; the shipped `SchemaV2.StoredSettings` uses `focusSeconds`,
  `shortBreakSeconds`, `longBreakSeconds` as `Double` — matching `data-model.md`'s documented seconds
  rationale, which the ADR predates and F10's sweep didn't reach. The ADR's *decision* (typed columns
  over a blob) is honoured; its specification of those columns is not.

- **[NEW-6] A test helper constant is both dead code and stale.**
  `SessionPersistenceCoordinatorTests.swift`'s `allNoticeClasses` is referenced nowhere in the tree
  (orphaned when F8's round-3 fix replaced the tautological per-class loop it fed), and lists 7 of
  `PendingNotice`'s 8 `CaseIterable` cases, silently omitting `.settingsUnreadable` — a reader takes
  its name as a completeness contract it no longer keeps.

- **[NEW-7] Two NFR descriptions claim a launch-path/process-start boundary the benchmarks don't
  actually cross — the numbers are measured, the stated boundary isn't.** `spec.md` §6's settings-load
  row says "launch-path benchmark against an on-disk store"; the number is
  `SettingsWriteLatencyBenchmarkTests.loadLatency`, a loop over an already-open container — a
  store-level benchmark, not a launch-path one. `test-plan.md`'s restore-latency row says "from
  process start"; `RestoreLatencyTests.launchToCorrectStateIncludingStoreOpen` starts its clock after
  seeding, at store construction — process start, `AppDelegate`, and menu-bar construction are outside
  the measured window (the test's own doc comment is honest about this; the artifact isn't). Same
  class as round 3/4's H10/G6, paid for twice already.

- **[NEW-8] F7's "single ModelContainer" guard covers the extracted function, not the one production
  call site that's actually reachable — and is skipped under the test harness.**
  `FocusBarApp.swift`'s `AppComposition.makeStores(from:)` call inside `applicationDidFinishLaunching`
  is gated by `isRunningUnitTests` and never executes under `xcodebuild test`; F7's new structural
  test proves `makeStores` itself is single-container, but a future edit that inlines a second
  container at the call site — one frame up — is invisible to it. `tasks/T14-wire-composition-root.md`'s
  "a repo-wide check confirms no second `ModelContainer`/store location is created for settings" DoD
  line is still unmechanized.

## Resolution

All 16 new findings, plus the four PARTIAL prior findings they capture (F2 → NEW-2, F6 → NEW-1a,
F15 → NEW-1b, F20 → NEW-4), → **fix now** (Andrii R, 2026-08-23), decided in one `AskUserQuestion`
round of four grouped questions:

- **Silent-loss bugs (NEW-1, NEW-1b)** — highest priority: re-arm `hasSurfacedCommitFailureSinceOpen`
  whenever staged settings change after a surfaced failure, and apply the edit in memory even when
  the store write itself is skipped on the discard path, so a second post-failure edit isn't dropped;
  give `SessionPersistenceCoordinator` a settings-scoped notice selector (e.g. `pendingSettingsNotice`)
  that `SettingsView` reads instead of filtering the single globally-ranked notice, so a settings
  failure can't be masked by an unrelated higher-priority session notice.
- **Untested UI seams (NEW-1a, its seven sites)** — apply the `PopoverView.focusPicker` seam pattern
  to `SettingsView`'s preset actions, both toggle bindings, the active-preset label, and the visible
  timing-note text; add the two composition-level tests for the ⌘, menu item's `target` and the
  popover button's action identity. One task can do the seam extraction once and cover all seven.
- **Note-firing logic (NEW-2, NEW-3)** — apply per-field gating to the committed-side comparison the
  same way F2's fix did for the staged side; drop the override-latched exclusion for a field genuinely
  staged this window.
- **Doc/hygiene batch (NEW-4 through NEW-8)** — strike the stale `sad.md` row; amend ADR-0003's column
  names with a one-line rationale; delete or replace the dead `allNoticeClasses` constant; reword the
  two NFR descriptions to the actual measured boundary; add the repo-wide `ModelContainer(` structural
  check T14's DoD already names.

None deferred, none dismissed.

## Gate

**CHANGES REQUESTED** — the 16 findings above return to `implement`, prioritising **NEW-1 / NEW-1b**
(the two silent-loss regressions — the fifth consecutive round in which a round's own fix introduced
a fresh stage-1 gap; this recurring pattern is now worth raising as its own item, not only fixing each
instance), then **NEW-1a** (the seven untested UI seams, one shared fix pattern), then **NEW-2 /
NEW-3** (the note-firing defects), then the **NEW-4 through NEW-8** hygiene batch. Re-review the
changed surface afterwards.
