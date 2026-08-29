---
status: Draft
owner: "Andrii R"
reviewers: ["Tech Lead", "Backend Lead"]
updated_at: "2026-08-24"
feature_size: "M"
---

# Test plan — settings-presets

Three immutable named rhythm presets plus durable, tunable rhythm settings, edited in the app's first
real window, with changes taking effect from the next segment (or the next terminal boundary, for
auto-start) and stated visibly rather than left for the Engineer to infer.

## Levels

`sad.md` frontmatter declares `target_surfaces: [desktop-app]`, so the component and e2e-through-UI
tiers apply; visual-regression is web-only and is dropped.

| Level | Scope | Strategy (generic — no tool names) |
|---|---|---|
| Unit | Pure logic: the three presets' numbers, floor-only duration/threshold validation, Custom derivation — no I/O. | In-memory, no external dependency. |
| Integration | The module against a real dependency it owns — `SettingsStore`, `SessionPersistenceCoordinator`, `SessionController` wired to a real (in-process) engine. | An ephemeral real SwiftData container (in-memory `ModelContainer`), never a mocked store; a real `TimerEngine` instance, never a mocked engine. |
| E2E | A full user-story flow through its real entry point (the composition root). | Launch the real app wiring against an ephemeral store; drive a launch → edit → quit → relaunch cycle, or the full restore-and-rhythm scenario matrix. |
| Component *(desktop-app)* | A SwiftUI view or AppKit window controller exercised in isolation — state → rendered output/interaction, no full app boot. | Render `SettingsView` / drive `SettingsWindowController` directly; assert output and behavior, not the whole app. |
| E2E-through-UI *(desktop-app)* | A user-story flow driven through the real settings window, not just the controller API. | Drive the flow through `SettingsWindowController`/`SettingsView` against an ephemeral store. |
| Load | NFR validation — only when an NFR carries a number. | The benchmark harness already in this repo, matching the Month 2 write-benchmark convention `sad.md` §1 references. |

## AC coverage

| AC (spec.md §5) | Test name (intent-based) | Level | Expected outcome |
|---|---|---|---|
| AC-01 — selecting a preset adopts its numbers | preset selection adopts the preset's four numbers and leaves toggles untouched | unit + component | The four rhythm numbers match the chosen preset immediately, the preset is shown active, and both toggles are unchanged |
| AC-01 — preset selection is available mid-session | selecting a preset while a focus is running stages the change like a hand edit | integration | The change is staged, not applied to the running segment, and is stated as pending for the next segment once committed (review round 4, F23: now genuinely driven through `selectPreset`, not only through hand-edited fields as AC-06's own rows do) |
| AC-01b — settings window opens, takes focus, and is a singleton | invoking the settings command opens one window that takes keyboard focus | component | A single window opens and takes focus |
| AC-01b — invoking the command again brings the same window forward | invoking the settings command twice never opens a second window | component | The existing window is brought forward, no duplicate window exists |
| AC-01b — closing commits staged edits and returns to menu-bar-only | closing the settings window commits pending edits and drops the Dock-less menu-bar state | component | Commit-on-close fires exactly once; the app's activation policy (no Dock icon) is unaffected |
| AC-01b — a failed commit keeps the window open, a second attempt is allowed to close | a write that cannot be made durable keeps the window open on the FIRST close attempt (AC-10's notice), but a SECOND attempt closes without retrying, so the window can never trap the Engineer (review round 4, F1) | component | First attempt: window stays open, notice shown. Second attempt: window closes, the commit is not retried a second time, and a fresh `show()` afterward resets to its own first-attempt behaviour |
| AC-02 — rhythm and toggles survive quit/relaunch | a stored rhythm and toggle states are offered back unchanged after relaunch | integration + e2e | The relaunched app offers the exact rhythm and toggle states it had before quitting, with no re-entry required |
| AC-03 — an invalid duration is refused inline | an empty, zero, negative, non-numeric, or non-finite duration is rejected in place | unit + component | The value is refused inline with a plain-language message naming that a positive length is required; the previously stored rhythm is untouched |
| AC-03 — a fractional-minute duration is accepted | a fractional-minute duration round-trips like the existing picker | unit | The fractional value is accepted, matching `menu-bar-mvp`'s picker |
| AC-04 — a threshold below one is blocked | a focuses-before-long-break value below 1 is rejected naming the rule | unit + component | The value is blocked, the message states at least one focus must precede a long break, no clamping occurs; the component test renders the threshold field's own inline error (distinct from AC-03's duration-field error test, review round 4, F17) |
| AC-04b — a corrupted stored value falls back to Deep Work | a stored rhythm field that fails the same floor-only rule never latches into a running segment | integration | The system falls back to Deep Work's number for just the invalid field(s) — every other stored field and both toggles pass through unchanged — shows a distinct notice naming that part of the rhythm could not be used, and the corrupted value never reaches a running segment; a total read failure (nothing could be read at all) shows a DIFFERENT, distinctly-worded notice rather than reusing "part of" (review round 3, H4/H11) |
| AC-05 — returning to a preset from Custom replaces all four numbers | selecting a named preset while shown as Custom re-adopts that preset fully | unit + component | All four numbers are replaced by the preset's, and the preset is shown active again. Re-upgraded to "unit + component" (review round 6, RD6-8 — this row went stale after round 5; suite name corrected review round 11, R11-10): `SettingsViewRenderingTests.activeRhythmLabelRendersTheRealName` asserts `SettingsView.activeRhythmLabel`'s EXACT string (not merely that some text renders), closing the "text content cannot be asserted" gap F17 originally found. The render-site half RD6-D deferred as "not achievable here" — whether `body`'s actual `Text(activeRhythmLabel)` call site uses that property, not just computes it — turned out to be achievable after all (review round 13, R13-9): RD6-D's reasoning was true of the PRESET BUTTONS (`.bordered`-style `Button`s genuinely don't materialize as introspectable AppKit controls in this headless host) but not of this plain `Text`. `activeRhythmLabelRendersAtItsOwnRenderSite` hosts the real view via `NSHostingView`/`fittingSize`, the same technique R12-3/R12-4 established for the notice banner and the timing notes, and mutation-confirms the render site: swapping `presetPicker`'s `Text(activeRhythmLabel)` for a placeholder collapses "Deep Work" and "Custom" to the same measured width. |
| AC-06 — a running segment finishes on its original values | editing a duration, threshold, or overtime toggle (by hand or via a preset) while a focus is running never alters that segment | integration | The running segment completes on its original latched values; the change is stated as applying from the next segment; the completed-session record reflects the values the segment actually ran on |
| AC-07 — auto-start lands at the next terminal boundary, not mid-segment | changing auto-start while a session is running takes effect at the next terminal boundary, worded distinctly from a duration change | integration | The change applies at the next terminal boundary (focus completing overtime-off, an overtime finishing, or a break running out), never mid-segment; ending early / converting to a break / reopening the app are not such boundaries |
| AC-08 — a one-shot override never carries forward | starting one focus at an overridden length leaves every later segment on the stored rhythm | integration | Only that one focus runs at the overridden length; the stored rhythm is unchanged; the next focus is offered the stored duration again; the overridden focus's completed record reports the overridden length as planned |
| AC-09 — a restored session shows which values differ from the current rhythm | a session restored across a rhythm change is shown running on its original values wherever they differ | integration + component | The restored segment continues on the durations/threshold it began with; the Engineer is shown exactly which of those differ from the current stored rhythm; auto-start is never listed among them |
| AC-10 — a settings write failure is reported, distinct from session loss | a rhythm that cannot be made durable produces a message that cannot be confused with a session-unprotected warning | integration | The Engineer is told plainly the rhythm was not saved, in text distinguishable from a session-durability warning; the settings failure counter is independent of the session counter |
| AC-11 — a history-open failure is reported correctly, not as session loss | a store that cannot be opened or migrated produces the correct failure message and does not block the app | integration | The Engineer is told the history could not be opened and has not been discarded (not the session-unsaved message); a focus can still be started and the rhythm can still be edited in memory for that launch |
| AC-12 — the rhythm is unreadable outside the app's own sandbox | the settings row lives in the same App-Sandbox-protected store as session history, with no second location | integration | The store file resolves inside the app's own sandbox container; no second storage location or network path exists for settings data |

**Restore-and-rhythm scenario matrix (spec.md §7 KPI)** — `restore-and-rhythm scenario matrix passes 100% across every timer-state × interrupted/not × rhythm-changed-while-closed combination`, e2e level, exercising AC-02/AC-04b/AC-06/AC-07/AC-09 together rather than in isolation, since an interaction across two of these edges (e.g. a restored session **and** a mid-cycle preset switch) would not be caught by any single per-AC integration test above.

## Edge cases / error paths

- Settings window invoked with no Dock icon and no main window visible (AC-01b) → a window opens and takes focus regardless of the app having no other visible surface.
- A stored settings row from before this feature ships (no row present, first launch after upgrade) → falls back to the Deep Work preset's numbers WHOLESALE, with no notice shown, since nothing was ever written. This is NOT the same shape as AC-04b's corrupted-value fallback, which replaces only the invalid field(s) since something WAS read (review round 3, H4/H11; distinguished in `data-model.md`'s migration-shape note).
- Auto-start toggled off then on again before the next terminal boundary arrives → only the value in force at the boundary governs; no partial or averaged effect.
- Ending a focus early, converting to a break, or reopening the app while a rhythm/duration change is pending (AC-07) → none of these count as the terminal boundary; the change still waits for a genuine boundary.
- Settings write fails, then a subsequent write succeeds (AC-10) → the failure counter resets on the next success, independent of the session-write counter (ADR-0002), and the "not saved" message stops appearing once a write succeeds.
- Migration runs past its NFR budget (§6: ≤ 2000 ms at ≥1000 records) → **not enforced at the code level** (review round 3, H10): `AppComposition.makeStoreContainer` opens the store synchronously and unbounded, so a migration that overruns the budget but completes yields `isDurable: true` with no notice, and a genuine hang blocks launch with no bound. The ≤ 2000 ms budget is a CI benchmark assertion only (see NFR validation below) — recorded as debt in `sad.md` §11 with an owner, not implied as a runtime guarantee here.

## Test data

- Seed strategy: `makeStoredSettings(...)` (Deep Work defaults, per-field overrides) and `makeCorruptStoredSettings(...)` (one field deliberately out of range) from `data-model.md` §Test fixtures, extending `Packages/FocusData/Tests/FocusDataTests/Support/Builders.swift`'s existing convention; reuses `makeTestStoreContainer()` / `makeStoreContainer(at:)` — `StoredSettings` is one more model in the same container, not a second store.
- Integration dependency: an ephemeral in-memory SwiftData `ModelContainer` per test, and a real (non-mocked) `TimerEngine` instance for the cross-context timing tests — never a mocked store or a mocked engine.
- Cleanup boundary: per-test — each test constructs its own in-memory container and controller instances; no shared mutable state carries between tests (matching the repo's existing `--no-parallel` package-test convention, `sad.md` §2).

## NFR validation (load)

- Settings save p95 ≤ 50 ms → scenario: ≥100 iterations of a settings write against a real on-disk store, assert p95 ≤ 50 ms, same harness as the Month 2 write benchmark.
- Settings load p95 ≤ 50 ms → scenario: ≥100 iterations of `SettingsStore.loadSettings()` against an ALREADY-OPEN real on-disk store, assert p95 ≤ 50 ms — measures the load call itself, not the launch path through container open (that boundary is the SEPARATE row below; `SettingsWriteLatencyBenchmarkTests.loadLatency`; reworded to the actual measured boundary, review round 6, RD6-1 — round 5's NEW-7 fix corrected this same claim in `spec.md` §6 but missed this sibling row).
- Launch to correct menu-bar state at ≥1000 existing records, store-open included → scenario: one launch-path benchmark against a seeded ≥1000-record store, assert wall-clock ≤ 500 ms from store construction (`AppComposition.makeStoreContainer`) through the full restore to correct menu-bar state — NOT from process start: `AppDelegate`, `NSApplication` startup and menu-bar construction are outside the measured window (`RestoreLatencyTests.launchToCorrectStateIncludingStoreOpen`; reworded to the actual measured boundary, review round 5, NEW-7).
- SchemaV1→V2 migration at ≥1000 existing records → scenario: one upgrade benchmark against a seeded ≥1000-record pre-migration store, assert completion ≤ 2000 ms. This benchmark is the ONLY enforcement of the budget — there is no code-level timeout, so a slow-but-completing migration in production yields no notice at all (review round 3, H10; `sad.md` §11 debt row).
- Writes caused by a timer tick: 0 → not a load scenario (no throughput/latency number to sustain) — asserted directly in the AC-06/AC-07 integration tests as a zero-write invariant across a tick-driven countdown.

Settings-window first paint (≤ 200 ms, target unpinned) and accessibility (keyboard + VoiceOver, no checklist yet) stay `<!-- N/A: no numeric/measurable NFR pinned in spec.md §6 yet -->` — inventing a number or a checklist here would contradict the spec, which explicitly defers both to `design`/`tasks`. Flagged here as an open follow-up rather than silently dropped: neither row can be load-tested until that boundary is pinned.

## CI placement

- On every PR: unit (presets, validation, Custom derivation) and the fast component tests (SettingsView/SettingsWindowController in isolation).
- On every PR: integration tests against the in-memory store and in-process engine (`SettingsStore`, `SessionPersistenceCoordinator`, `SessionController` timing tests) — they're fast enough (ephemeral, in-memory) to gate every PR, matching how `session-persistence`'s existing integration suite already runs on every PR per `sad.md` §2.
- On schedule / pre-release: the e2e launch/quit/relaunch flow, the e2e-through-UI flows, the restore-and-rhythm scenario matrix, and the four load/benchmark scenarios — heavier and slower, run less often but before any `v0.3.0` tag.
