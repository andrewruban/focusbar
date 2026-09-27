# Review — session-flow — round 2 — 2026-09-17

**Verdict: CHANGES REQUESTED**

| | |
|---|---|
| Scope | `git diff e9f07ab7..HEAD` on `sdd/session-flow` — round 2, re-reviewing the whole feature diff after commit `13b2f89` (round 1's F1–F13 fix pass) |
| Diff stat (whole feature) | 78 files, 5,668 insertions / 53 deletions |
| Fix-commit stat | `13b2f89` alone: 28 files, 722 insertions / 75 deletions |
| Reviewers | three clean-context `sdd:reviewer` passes (opus, effort high, run in parallel, whole-feature diff, independent of each other): (1) stage-1 §4 US + §5 AC end-to-end trace, with explicit per-finding F1–F13 genuinely-fixed/partially-fixed/not-fixed/regressed verdicts; (2) stage-2 conventions/error-edge-handling/concurrency/security/boundary-violations, closest scrutiny on the fix commit; (3) test adequacy — verifies F12's strengthened assertions and F13's new benchmarks are honest, sweeps the new regression tests for tautologies |
| Baseline read | `spec.md` §4/§5/§6/§6.1/§7/§8, `sad.md` §5/§6/§8/§9/§10 + `target_surfaces`, all three Accepted `adr/`, `data-model.md`, `migrations/`, `tasks.json`, `tasks/tracker.md`, `CONTEXT.md`, `CLAUDE.md`, `docs/features/session-flow/_review/review-2026-09-17.md` (round 1's record and its 13 findings), `docs/user-guide/notifications.md`, `docs/troubleshooting/notifications.md` |
| Gate | `make vet` → clean (`Build complete! (0.76s)`, `0.77s` on independent re-run). `make test` → green: FocusData 59 tests/11 suites (storage budget measured 806–843 B/record retained, well under the 2 KB target), app-bundle `xcodebuild test` exit 0 under `set -o pipefail`. Confirmed independently by two of the three reviewers plus the parent session. |

## Trace summary

Round 1 found six ACs where correct, tested model-level logic was unreachable in the real running app because of a composition-root wiring gap — a defect class a model-only test suite structurally cannot see. **That same defect class recurred in this fix pass**, in some of the very regression tests written to close it: the notification-delegate install (F3) and the autocomplete suggestion list (F1's render half) are both now *code*-correct but still reachable by no test that would fail if the wiring regressed — deleting the fix line, or the rendering block, leaves the whole gate green. Independently, all three new UI surfaces added this round (Settings notification/sound section, recent-task removal control, note-prompt view) render through zero UI-layer tests, the identical gap shape.

Beyond the recurrence, three genuinely new stage-1 gaps surfaced from tracing the fix commit's changed control flow rather than re-checking round 1's citations: a chained focus's inherited intent is never persisted to the stored session record (only shown on screen); a focus that completes during a sleep/wake reconcile silently drops its typed name from history (the reconcile short-circuit is broader than AC-08 requires); and pausing a titled focus blanks its displayed name mid-session.

Stage 2 found the fix commit repeated, on a new surface, exactly the defect it had just fixed on another: F9 taught the mute toggle "only commit displayed state on a successful write," but the note prompt (fixed in the same commit, one file away) still discards the user's typed text on a failed write — the one path spec §7 names a zero-tolerance KPI for. It also found the new `.enrichmentWriteFailure` notice reaches only the popover, not the Settings window where two of its three producers actually live, and an async-ordering doc comment that overclaims a guarantee the code doesn't structurally provide (though the runtime behavior is very likely correct today).

## Findings and resolutions

All findings resolved with the user (Andrii R) via `AskUserQuestion`, in five rounds ordered by severity. Citations below are as reported by the reviewers; verify current line numbers when re-entering `implement`, per `CLAUDE.md`'s cite-by-symbol convention — these are a snapshot at review time.

### Group 1 — Stage-1 (AC-blocking), carried over or partially fixed from round 1

- **[R2-F1] Notification delegate install is pinned by no test; `willPresent` was never implemented, suppressing foreground delivery.** `App/FocusBar/FocusBarApp.swift` (delegate install, ~line 70), `App/FocusBar/Notifications/NotificationManager.swift` (~lines 218-231). AC-07/AC-09. Triple-corroborated on the untested-install half. → **Fix now**: implement `willPresent` returning `[.banner, .list]`; add a composition test asserting the fake center's `delegate` is set by `wireNotificationAndSound`.
- **[R2-F2] The post-upgrade note-prompt backfill was silently dropped; round 1's resolution record incorrectly states nothing was deferred.** `Packages/FocusData/Sources/FocusData/Schema/SchemaV1.swift` (~line 23), `App/FocusBar/Popover/NotePromptModel.swift` (~lines 38-51); `docs/features/session-flow/_review/review-2026-09-17.md` line 80. AC-12. → **Fix now**: bound `NotePromptModel.refresh()` to sessions completed after the feature's first-launch date (app-layer only, no migration); correct round 1's record to state this was in fact deferred by the fix commit, now resolved here.
- **[R2-F3] A chained focus's inherited intent is never persisted — only shown on screen.** `Packages/FocusCore/Sources/FocusCore/Engine/Transitions.swift` (~line 143, `title = nil`), `App/FocusBar/Session/SessionController.swift` (~line 348). AC-14. → **Fix now**: persist the inherited intent as an enrichment-side association keyed on `FocusSession.id` (keeps `FocusCore` storage-free); extend `SessionControllerIntentInheritanceTests` to assert the recorded title.
- **[R2-F4] A focus completing during a sleep/wake reconcile never records its typed name into history.** `App/FocusBar/Session/SessionPersistenceCoordinator.swift` (~lines 593, 631-632). AC-04/AC-08. → **Fix now**: un-gate `recordTaskName` from `isApplyingControlledReconcile` (notification/sound suppression stays gated); add a reconcile-across-sleep regression test.
- **[R2-F5] Pausing a titled focus blanks its displayed intent mid-session.** `App/FocusBar/Session/SessionController.swift` (~line 576). AC-01. → **Fix now**: include `.paused` alongside `.focus`/`.overtime` in the state check; add a pause/resume case to `PopoverViewDisplayedIntentTests`.
- **[R2-F6] Three new UI surfaces render through zero UI-layer tests.** `App/FocusBar/Settings/SettingsView.swift` (~lines 221-224), `NotificationSoundSectionView.swift`, `RecentTaskHistoryView.swift`, `App/FocusBar/Popover/NotePromptView.swift`. AC-05/AC-10/AC-11/AC-12. Independently found by all three reviewers. → **Fix now**: add `NSHostingView` + `fittingSize` height-diff tests per surface (the repo's existing idiom, per `SettingsViewTests`/`PopoverViewTests`), plus a real hosted-click test for the removal control.
- **[R2-F7] The autocomplete suggestion list is still not provably wired end-to-end — F1's render half, one layer down.** `App/FocusBar/Popover/FocusPickerView.swift` (~lines 170-178, 195). AC-03. → **Fix now**: extract a `SuggestionListView(names:onSelect:)` testable via plain `[String]`; add a `PopoverViewTests` case asserting render + selection.

### Group 2 — Stage-2 (quality), one triple-corroborated residual of F7 plus new defects in the fix commit

- **[R2-F8] `recordTaskName` is the one enrichment write still bypassing the F7 failure counter.** `App/FocusBar/Session/SessionPersistenceCoordinator.swift` (~lines 631-632). AC-04. Triple-corroborated. → **Fix now**: route through `performEnrichmentWrite`; extend the counter's doc comment to name all four writes; add a throwing-store test case.
- **[R2-F9] A failed note-save discards the user's typed text — spec §7's zero-tolerance KPI path.** `App/FocusBar/Popover/NotePromptModel.swift` (~lines 62-63, 70-71). AC-12. → **Fix now**: only clear `pendingSession` on a successful `attachNote`, mirroring F9's own fix to the mute toggle in the same commit.
- **[R2-F10] Failed mute/history-removal writes show no message in the Settings window, where two of the three producers live.** `App/FocusBar/Session/SessionPersistenceCoordinator.swift` (~line 71, `settingsNoticePriority`). AC-05/AC-10/AC-11. → **Fix now**: add `.enrichmentWriteFailure` to `settingsNoticePriority`; add a test asserting `pendingSettingsNotice` after a throwing Settings-originated write.
- **[R2-F11] A successful retry after a failed enrichment write leaves the stale failure banner on screen.** `App/FocusBar/Session/SessionPersistenceCoordinator.swift` (~lines 576-578). AC-10. → **Fix now**: call `refreshPendingNotice()` on success when `pendingNotice == .enrichmentWriteFailure`, mirroring `commitSettings`'s existing pattern.
- **[R2-F12] The F8 generation-guard doc comment overclaims synchronicity the code doesn't structurally provide.** `App/FocusBar/Notifications/NotificationManager.swift` (~lines 55-62 vs. 111-118). AC-09. → **Fix now** (code, not just doc): bump the generation counter synchronously at the top of `observe()` and capture it into the spawned `Task`, removing the implicit main-actor-Task-FIFO dependency entirely.

### Group 3 — Test-strength and NFR-honesty (test-adequacy pass)

- **[R2-F13] F13's two new write-latency benchmarks measure an in-memory store, defeating the ≤50ms disk-I/O budget they claim to check.** `Packages/FocusData/Tests/FocusDataTests/SessionEnrichmentWriteLatencyBenchmarkTests.swift`. Cites the repo's own `Support/Builders.swift` doc naming a prior round (21/F174) that fixed this exact defect class for a different test. → **Fix now**: switch both to `makeStoreContainer(at:)` over a temp directory, matching `StorageBudgetTests`'s own pattern.
- **[R2-F14] Test-strength batch (4 items, bundled per round 1's F12 precedent):** (a) the extended storage-budget test never confirms the 1500 `attachNote` writes actually landed a `StoredSessionNote` row; (b) the `removeTaskName` routing test is satisfiable by an implementation that bypasses the coordinator entirely; (c) `SoundPlayerTests` asserts only the `SystemSound` enum case, never OQ4's committed `'Glass'`/`'Pop'` raw values; (d) the mute-read failure path (fail-open) has no test. → **Fix now, all four**.

### Group 4 — Housekeeping

- **[R2-F15] Stale "four memory-only notices" comment; discarded `wireNotificationAndSound` return value.** `Packages/FocusData/Sources/FocusData/SessionStore.swift` (~line 88); `App/FocusBar/FocusBarApp.swift` (~line 705). → **Fix now, both**: correct the count to five (or cite `PendingNotice.isDurable` instead of re-stating it); retain the wiring's return value with a comment noting `UNUserNotificationCenter.delegate` is weak.

### Deferred (recorded in spec.md §8, owner Andrii R)

- **[R2-F16] `NotePromptModel.refresh()` is an unbounded per-session actor round-trip on every popover open.** Latent NFR concern, not an AC violation today; the fix touches the `SessionEnrichmentStoring` port shape, a larger change than the rest of this batch. **Deferred.**
- **[R2-F17] `performEnrichmentWrite`'s nil-enrichment-store guard returns success (not failure) when no store is configured.** Reinstates F9's shape through a different door; currently unreachable in production (`resolveLaunchStores` always threads a real store). **Deferred** as a defensive-programming concern.

### Verified clean / genuinely fixed (no further finding)

- F4 (early-end history pollution), F6 (break-end sound), F8 (staleness-token race — the generation guard itself is correct; only its doc comment needed the R2-F12 fix), F9 (mute false-success), F10 (unclearable no-op prompt), F11 (inert `.sound` option), F12 (four weakened assertions), F13's storage-budget-test extension (the 200-char note is now included, correctly) — all confirmed **GENUINELY FIXED** by the stage-1 reviewer's explicit per-finding pass.
- ADR-0001, ADR-0002, ADR-0003 all still hold. `FocusCore` imports only `Foundation`. The 22-line `SessionStoring.swift` change (one new `PendingNotice` case) is within `spec.md` §8 OQ2's explicitly sanctioned extension pattern — no violation of the frozen `timer-core` public API.
- AC-02, AC-06, AC-07b, AC-08, AC-09 (core no-op + the F8 race case), AC-13, AC-15 — each traces spec → flow → data-model → task → code → a genuine test, unchanged from round 1's clean bill.

## Resolution

All 17 actionable findings + 2 defensible deferrals resolved via `AskUserQuestion` (Andrii R, 2026-09-17): **15 of 17 "fix now" items** (R2-F1–R2-F15, several bundled) return to `implement`; **2 items** (R2-F16, R2-F17) move to `spec.md` §8 Open Questions with owner Andrii R. None dismissed as not-an-issue.

## Gate

**CHANGES REQUESTED** — all Group 1–4 findings return to `implement`. Priority: **R2-F1–R2-F7** (stage-1, AC-blocking — the recurring wiring-untested-by-model-tests defect class, plus three newly-found persistence/display gaps), then **R2-F8–R2-F12** (stage-2 major), then **R2-F13–R2-F15** (test-strength/NFR/housekeeping). Re-review the changed surface afterward — **round 3**, filed as `review-2026-09-17-round3.md` if it lands same-day.

Positive signal: the underlying fixes for 8 of round 1's 13 findings (F4, F6, F8's mechanism, F9, F10, F11, F12, F13's storage-budget half) are now genuinely solid and independently re-verified. No AC dropped out of the spec→design→data-model→tasks→code chain entirely; all three ADRs hold; the gate is green throughout. The pattern worth naming explicitly for the next pass: **every recurring gap this round was a test that proves the model is correct without proving the model is connected to what the user actually sees or taps** — when this feature's fixes land, prioritize wiring each fix's regression test to the real composition root or the rendered view, not the class it wraps.
