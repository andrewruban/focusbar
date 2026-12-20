# Review — settings-presets — 2026-08-23 (round 4)

**Verdict: CHANGES REQUESTED**

| | |
|---|---|
| Scope | `git diff 7ffbd12..HEAD` on `sdd/settings-presets` — re-review of the four fix commits `ff6efc2`, `8903d8e`, `6c4605d`, `1b469ae` against the prior record, `_review/review-2026-08-23.md` (round 3, H1–H16) |
| Diff stat | 71 files, +7102 / −60 (whole feature); the four fix commits alone touch `App/FocusBar`, `App/FocusBarTests`, `Packages/FocusCore`, `docs/features/settings-presets/`, `docs/user-guide/presets.md` |
| Reviewers | three clean-context `sdd:reviewer` passes (opus, effort high, run in parallel), each with its own throwaway clone/worktree for mutation testing (never the user's tree): (1) H1–H8 fix verification by mutation + probe; (2) H9–H16 fix verification by mutation + probe, plus artifact cross-checks; (3) whole §4 US + §5 AC end-to-end trace with mutation testing on every AC, independent of the H-finding verification |
| Baseline read | `spec.md` (§4, §5, §6, §7, §8), `sad.md` (§6, §8, §10, §11, frontmatter `target_surfaces`), all three Accepted `adr/`, `data-model.md`, `test-plan.md`, `tasks.json`, `tasks/tracker.md`, all `tasks/T*.md`, `CONTEXT.md`, `docs/features/timer-core/contracts/public-api.md`, `CLAUDE.md`, `ROADMAP.md`, `docs/user-guide/presets.md`, `_review/review-2026-08-22.md`, `_review/review-2026-08-22-round2.md`, `_review/review-2026-08-23.md` |
| Gate | `make vet` → clean; `make test` → **green**: FocusCore 88/88, FocusData 36/36, app bundle `xcodebuild test` exit 0 — re-run independently by all three reviewers (in clones/worktrees) and by this pass, not read from a claim |
| Prior-round findings | 16 of 16 (H1–H16) re-verified against the code: **10 RESOLVED**, **6 PARTIAL** (H5, H8, H10, H11, H13, H15, H16 — see below; H16 counted once, folded into the F6/F10 trace) |

## Trace summary

Round 3's regression pattern repeated a third time. Twelve of round 3's sixteen findings are genuinely
closed and mutation-proven: H1, H2, H3, H4, H6, H7, H9, H12, H14 are fully RESOLVED; H10, H11, H13 are
PARTIAL only because the agreed artifact-sync half of the fix didn't reach every file it needed to.
H5, H8, H15, H16 are PARTIAL because the code fix landed and is genuinely load-bearing, but each opened
a new gap of its own.

The most serious of those new gaps was found **independently by all three reviewers**, from three
different angles (mutation on H15's own test, probe against the real composition wiring, and a stage-2
sweep of AC-11's "the app does not block" clause): on a non-durable or write-failing store, the settings
window can never be closed. H15's fix — keep the window open until the commit succeeds, so the failure
is stated at the moment it happens — is the right shape, but on a *persistently* failing store there is
no second path to close, so the window becomes a trap for the rest of the launch. This is round 3's own
warning ("round 2's fixes introduced three new stage-1 regressions") recurring one round later, in a
different subsystem.

The whole-chain mutation trace (reviewer 3) additionally found that several ACs believed "done" since
earlier rounds are proven by no test at the seam that actually matters: the composition-root line that
forwards a committed setting to the running engine, the settings-store upsert path for five of six
fields, the popover's only working Settings entry point, and AC-12's "one physical store" claim can all
be deleted or violated with the full gate staying green.

Verified clean and worth recording: `FocusCore` imports only `Foundation` (no AppKit/SwiftUI/SwiftData);
SwiftData stays inside `FocusData` and the app target; every store write still routes through
`SessionPersistenceCoordinator`; `docs/features/timer-core/contracts/public-api.md` is byte-identical
across the diff; ADR-0001/0002/0003 are honoured; the `SettingsRestoreMatrixTests` 6×2 scenario matrix
now genuinely exercises `applyCommittedSettings` against the production comparison target (closing H13c);
H4's `.settingsUnreadable`/`.corruptedSettings` split is real end-to-end; H14's counter/notice agreement
holds; H6's un-dismissed AC-10 path is now tested; no `SessionPersistenceCoordinator` doc comment was
stripped (the file is +32/−7 across the four commits, all deletions replaced by longer text at the same
site).

## Prior-round findings — verdicts

| # | Verdict | Note |
|---|---|---|
| H1 | **RESOLVED** | `SessionController.tick()`'s `consulted` gate now requires `newCase != priorCase` before consulting auto-start. Mutation-confirmed: reverting to the round-3 predicate turns two tests red. |
| H2 | **RESOLVED** | `isContinuationOfSameSegment` scopes the `hasLiveCommitSinceSegmentStart` reset to genuine boundaries. Mutation-confirmed red on revert. |
| H3 | **RESOLVED** | Same gate; mutation-confirmed the AC-09 false-note resurrection is closed for pause and overtime rollover. |
| H4 | **RESOLVED** | `.corruptedSettings` split into `.settingsUnreadable` (total) and a distinct per-field copy containing "part of". Mutation-confirmed. |
| H5 | **PARTIAL** | The live-preview path is real and load-bearing (mutation-confirmed), but the whole-struct gate it uses reintroduces false notes — see **F2**, **F3**. |
| H6 | **RESOLVED** | `.settingsWriteFailure` now ranks above `.historyUnavailable`; the un-dismissed path is tested. Mutation-confirmed. |
| H7 | **RESOLVED** | Each `SettingsView` note test now has an isolated precondition; deleting either note independently now fails exactly one test. G2's original hole is closed. |
| H8 | **PARTIAL** | The popover now genuinely offers the stored focus duration and reaches production code — but the rendered button is unguarded by any test. See **F8**. |
| H9 | **RESOLVED** | All five UI-clause deletions (preset picker, inline error, both timing notes, restored-differences note) now turn the gate red individually. |
| H10 | **PARTIAL** | `spec.md` §6 and `sad.md` QG-3 are honestly amended; `sad.md` §11 carries the debt row. `test-plan.md` was not touched and still promises a code-level bound. See **F11**. |
| H11 | **PARTIAL** | `spec.md` AC-04b, the port doc, and the notice copy agree on the per-field fallback. Six further artifacts (tasks.json T7 DoD, the T7 task file, `sad.md` §6/§8, `data-model.md`, the down-migration doc) still describe a whole-rhythm reset. See **F10**. |
| H12 | **RESOLVED** | Break-running-out and the reopen-non-boundary are both tested; mutation-confirmed on the `breakRunning` clause. |
| H13 | **PARTIAL** | (a) and (c) genuinely fixed and mutation-confirmed — the un-seeded fallback is guarded, and `SettingsRestoreMatrixTests` now compares against the real `lastAppliedSettings`. (b) the "hosts the real view" test is decorative — see **F14**. |
| H14 | **RESOLVED** | Counter reset moved inside the durable branch; the non-durable path increments. Mutation-confirmed. |
| H15 | **PARTIAL** | Both halves are load-bearing (inline notice, keep-open-on-failure), but the chosen mechanism has no discard/force-close path, so a persistently failing store leaves the window permanently open. See **F1**. |
| H16 | **PARTIAL** | The popover "Settings…" affordance renders and is reachable — but the composition-root wiring that connects it to `SettingsWindowController` is executed by no test. See **F6**. |

## Findings

### Stage 1 — AC compliance

- **[F1] SEVERE — on a non-durable/write-failing store, the settings window can never be closed.**
  `App/FocusBar/Settings/SettingsWindowController.swift:82-96` (`windowShouldClose` only calls
  `window.close()` when `commitOnClose()` / `commitSettings` returns `true`) against
  `App/FocusBar/Session/SessionPersistenceCoordinator.swift:403-439` (`commitSettings` falls through to
  `return false` on every write while `isStoreDurable == false`). Probe-verified independently by all
  three reviewers against the real `AppComposition` wiring: three consecutive `performClose(nil)` leave
  the window open and `consecutiveSettingsWriteFailures` climbing (1, 2, 3). Violates **AC-01b**
  ("closing it returns the app to ordinary menu-bar-only operation") and **AC-11** ("the app does not
  block: … the rhythm can still be edited, running in memory for that launch") — this is exactly AC-11's
  Given state. Makes `docs/user-guide/presets.md`'s "The app keeps working in memory for that launch
  either way" untrue of this window. Introduced by `6c4605d` (H15's fix). Third consecutive round in
  which a round's own fix introduced a fresh stage-1 regression (round 2→3: G1/G3 → H1-H3; round 3→4:
  H15 → F1).
- **[F2] The staged-preview note fires for a field the Engineer never staged.**
  `App/FocusBar/Session/SessionController.swift:222-230`, rendered at `SettingsView.swift:241`. The
  guard is `staged != applied` — any edit anywhere in the window — after which every field is compared
  `staged` vs. `latched`. Probe-verified: toggling only auto-start renders the next-segment rhythm note
  for a focus-duration difference nobody touched, on top of the AC-09 note that already explains that
  difference. Violates **AC-06**, **AC-07** (whose note must be "distinct rather than repeating the
  next-segment wording"). Introduced by `6c4605d`.
- **[F3] During a one-shot-override segment, a genuine staged focus-length edit gets no live note.**
  `App/FocusBar/Session/SessionController.swift:225` (`!isOneShotOverrideSegment && staged.focusDuration
  != latched.focusDuration`). Probe-verified: editing Focus during a running override yields
  `hasPendingSegmentRhythmChange(against:) == false`; the note only appears on a later reopen. The
  override exclusion is correct for AC-09's restored-difference report but wrong here. Violates
  **AC-06**. Introduced by `6c4605d`.
- **[F4] AC-06/AC-07's composition-root wiring is executed by no test.**
  `App/FocusBar/FocusBarApp.swift:128` (`controller?.applyCommittedSettings(settings)` inside
  `settingsController.onCommit`). Mutation-verified: deleting the line leaves the whole app bundle
  green — the app still persists an edited rhythm and still shows the pending-change note, but the
  engine never receives it, making the note a lie for that run. Every AC-06/AC-07 test drives
  `applyCommittedSettings` directly on `SessionController`, none through the composition-root seam.
- **[F5] AC-02's upsert path is untested for five of six fields.**
  `Packages/FocusData/Sources/FocusData/SettingsStore.swift:36-40`. Mutation-verified: hardcoding
  `shortBreakSeconds`, `longBreakSeconds`, `focusesBeforeLongBreak`, `overtimeEnabled`, or
  `autoStartEnabled` on the update-over-existing-row branch each leaves the gate green (only
  `focusSeconds` is guarded). `SettingsStoreTests.swift:32` asserts only `rows.count == 1` and
  `focusDuration`. Every second-and-later save in the product's life goes down this branch.
- **[F6] AC-01b's only reachable entry point is wired by untested code.**
  `App/FocusBar/FocusBarApp.swift:146-149` (the second `menuBar.setPopoverContent(PopoverView(…
  onOpenSettings: …))` swap). Mutation-verified independently by all three reviewers: deleting the swap
  leaves the app bundle green. By the code's own comment, ⌘, is unreachable in AC-01b's Given ("no
  window currently visible" ⇒ FocusBar is not the active app), making this popover button the one
  working path — and it is unprotected.
- **[F7] AC-12's "one physical store, no second location" claim is untested.**
  `App/FocusBar/FocusBarApp.swift:415`. Mutation-verified: replacing the settings container with a
  second, on-disk container at a shared user-visible location keeps the whole gate green. The existing
  test (`CompositionPersistenceTests.swift:513`) proves the *supplied* container holds the row, never
  that only one container is constructed. T14's DoD line "A repo-wide check confirms no second
  `ModelContainer`/store location is created for settings" is unchecked.
- **[F8] H8's rendered popover affordance is unguarded.**
  `App/FocusBar/Popover/FocusPickerView.swift:102-107`. Mutation-verified: deleting the
  `if let storedFocusDuration { Button(…) }` block (keeping the stored property) leaves the app bundle
  green. `PopoverViewTests` asserts only the property value and re-drives `onStart` by hand — neither
  requires anything to render.
- **[F9] AC-02's UI half is uncovered.**
  `App/FocusBar/Settings/SettingsView.swift:27-30` (`SettingsFormModel.init` seeding the four text
  fields). Mutation-verified: seeding all four to `""` instead of the loaded rhythm leaves the gate
  green. No component-level test asserts the window *shows* the restored rhythm on open.

### Stage 2 — quality, honesty, test adequacy

- **[F10] H11's per-field-fallback wording is stale in six artifacts.** `spec.md` AC-04b, the
  `SessionStoring` port doc, and the notice copy agree — but `tasks.json` (T7 `dod`),
  `tasks/T7-coordinator-restore-fallback.md`, `sad.md` §6 and §8, `data-model.md`, and
  `migrations/01_add_storedsettings.down.md` still describe a whole-rhythm/four-number reset.
- **[F11] H10's honesty amendment stops at spec/sad; test-plan.md still promises a code-level bound.**
  `test-plan.md:61,74` — both rows are now directly contradicted by `spec.md` §6 / `sad.md` QG-3, which
  correctly say the timeout is enforced by the benchmark only.
- **[F12] `allowProgrammaticClose`'s doc comment states a factually wrong reason.**
  `App/FocusBar/Settings/SettingsWindowController.swift:63-67` claims `close()` "synchronously
  re-invokes this same delegate method"; `NSWindow.close()` does not send `windowShouldClose(_:)` (only
  `performClose(_:)` does). Mutation-verified: the flag, the early return, and both assignments can all
  be deleted with the gate green.
- **[F13] `isContinuationOfSameSegment`'s doc comment overclaims.**
  `App/FocusBar/Session/SessionController.swift:383-389` — the comment asserts "every other differing
  pair is a genuine boundary", but `.paused → .idle` (a cancel that ends the segment) and
  `.idle → .paused` (a restored-paused snapshot) both match the continuation predicate. No live
  production path reaches it (latent), but the comment states behavior the code doesn't have.
- **[F14] H13(b)'s "hosts the real view" test is decorative.**
  `App/FocusBarTests/SettingsWindowControllerTests.swift:73-108` — the assertion depends only on
  `SettingsController.stagedSettings`, never on anything the rendered view produces. Reverting the
  content closure to `AnyView(EmptyView())` leaves the gate green.
- **[F15] The settings window's notice surface renders whichever notice ranks globally highest, with no
  refresh-on-open.** `App/FocusBar/Settings/SettingsView.swift:161-165` renders `persistence.pendingNotice`
  unfiltered; unlike the popover (`onWillShowPopover` → `refreshPendingNotice()`), the settings window has
  no equivalent hook. Compounds **F1**: on a throwing store, the window both refuses to close and may show
  a higher-priority, unrelated notice instead of the settings-specific one.
- **[F16] The user guide wasn't updated for round 4.** `docs/user-guide/presets.md:15` still names ⌘, as
  the only entry point (unreachable per the code's own comment in AC-01b's Given); the popover "Settings…"
  affordance added this round is undocumented; `:48-49`'s "The app keeps working in memory for that
  launch either way" is untrue while **F1** stands.
- **[F17] test-plan.md's AC→test map still overclaims after H9.** `test-plan.md:37` has no row for the
  new keep-open-on-failed-write behavior (AC-01b); `:41` and `:43` claim "component" level for AC-04 and
  AC-05 where only unit-level model tests exist.
- **[F18] The `default.store` leak guard doesn't scan for the new entity.**
  `App/FocusBarTests/CompositionDegradedStoreTests.swift:66` scans for
  `ZSTOREDFOCUSSESSION`/`ZSTOREDLIVESNAPSHOT` only; a settings-only container leak (the shape **F7**'s
  mutation shows is possible) carries `ZSTOREDSETTINGS` and would slip past.
- **[F19] tracker.md omits T14's unchecked manual-verification DoD lines.**
  `tasks/tracker.md:26-45` marks T14 done with no caveat, while `tasks/T14-wire-composition-root.md:34,36`
  has two unchecked lines: the real-app launch/edit/quit/relaunch check, and the repo-wide
  second-container check.
- **[F20] sad.md §11 contradicts spec.md §8 on closed open questions.**
  `sad.md:450,452` still list two questions `spec.md:346-350,359-363` closed in round 2 (G16) as open;
  `sad.md:446` still calls the AC-11 notice path "not yet written" though T8 shipped it.
- **[F21] spec.md §8 OQ-2's due date has elapsed while the decision has shipped.**
  `spec.md:341-345` — due "before `sdd:tasks`"; tasks, implementation, and three review rounds are
  behind, and the code implements the stated default.
- **[F22] The crash-safety overflow ceiling is a duplicated magic number with nothing pinning it.**
  `App/FocusBar/Settings/RhythmValidation.swift:22` (`1e15`) and
  `Packages/FocusData/Sources/FocusData/SettingsStore.swift:65` (`1e15`) — the app-side comment claims
  they "mirror" each other, but no test asserts the two stay equal.
- **[F23] test-plan.md's AC-01 row claims a test that doesn't exist.**
  `test-plan.md:34` — no test calls `selectPreset` mid-session; the claim is vacuously true (there is no
  gating code either) but reads as verified.
- **[F24] US-08's core claim is carried only by an AC tagged to US-01.**
  `spec.md:130-135,139-146` — AC-01, not AC-07, carries the toggle-independence clause; AC-01 isn't
  cross-tagged to US-08. Traceability nit only — the behavior is implemented and tested.

## Resolution

All 24 findings (F1–F24) → **fix now** (Andrii R, 2026-08-23), decided in two `AskUserQuestion` rounds
grouped by severity/theme (stage 1: F1 alone / F2+F3 / F4+F5+F6+F7 / F8+F9; stage 2: F10+F11+F16+F17+F19+
F20+F21 (artifact drift) / F12+F13+F22 (dead/latent code) / F14+F18 (decorative tests) /
F15+F23+F24 (low-severity nits)). None deferred, none dismissed.

- **F1** — highest priority: give the window a discard/force-close path once the failure has been shown
  (e.g. accept the in-memory write as "succeeded" for that launch, or allow a second close attempt to
  proceed), and bound the failure counter so repeated close attempts on one edit aren't counted as N
  failures.
- **F2, F3** — gate the live-preview note per field (`staged.X != applied.X && staged.X != latched.X`)
  instead of one whole-struct inequality; exclude `focusDuration` from override-suppression only when it
  was not staged this window.
- **F4, F5, F6, F7** — add the four missing seam tests: composition-root test asserting a committed
  setting reaches the running `SessionController`; a full-round-trip `SettingsStore` test overwriting
  every field; a composition test invoking the popover's `onOpenSettings` and asserting the window opens;
  a structural test asserting exactly one `ModelContainer`/store location for settings.
- **F8, F9** — add a `PopoverViewTests` render assertion distinguishing `storedFocusDuration` nil vs.
  set; add a `SettingsFormModelTests` assertion that a freshly-constructed model's four texts equal the
  loaded rhythm.
- **F10, F11, F16, F17, F19, F20, F21** — sync all named artifacts (tasks.json, T7 task file, sad.md §6/
  §8/§11, data-model.md, migration doc, test-plan.md, tracker.md, user-guide, spec.md §8) to the current
  shipped behavior in this pass.
- **F12, F13, F22** — delete or correct the two wrong doc comments; expose the overflow ceiling from one
  place so the validator reads it instead of duplicating the literal, or pin the two with a test.
- **F14, F18** — assert something only the rendered `SettingsView` can produce; add `ZSTOREDSETTINGS` to
  the leak-guard's entity scan.
- **F15, F23, F24** — filter the settings window to settings-specific notice classes and call
  `refreshPendingNotice()` on `show()`; drop or implement the AC-01 mid-session test-plan row; cross-tag
  AC-01 with US-08.

## Gate

**CHANGES REQUESTED** — F1–F24 return to `implement`. Ship is blocked until all are green, prioritising
**F1** (the unclosable window — the third consecutive round's fix has introduced a fresh stage-1
regression; this pattern itself is worth attention going into the next TDD pass, not just the individual
fix), then F2–F9 (the remaining stage-1 gaps), then the stage-2 batch. Re-review the changed surface
afterwards.
