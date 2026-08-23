# Tracker — settings-presets

> Status of every task in the epic. `implement` updates `done` as it commits each task.
> States: `todo` · `in_progress` · `blocked` · `review` · `done`.

| # | Task | Layer | Owner | Estimate | Blocked by | Status |
|---|---|---|---|---|---|---|
| T1 | Promote staged SchemaV2 into FocusData | migration | Tech Lead | S | — | done |
| T2 | SettingsStoring port protocol | ports | Tech Lead | S | — | done |
| T3 | SettingsStore (SwiftData impl) | infra | Tech Lead | M | T1, T2 | done |
| T4 | Presets + validation + Custom derivation | domain | Tech Lead | M | — | done |
| T5 | SettingsController (staged edits, commit-on-close) | app | Tech Lead | L | T2, T3, T4 | done |
| T6 | Coordinator: settings write + own failure counter | app | Tech Lead | M | T3 | done |
| T7 | Coordinator: settings restore + AC-04b fallback | app | Tech Lead | M | T6, T4 | done |
| T8 | AC-11 misattribution fix | app | Tech Lead | S | T7, T1 | done |
| T9 | Engine wiring + next-segment/next-boundary timing | app | Tech Lead | M | T5 | done |
| T10 | Restored-session value diff | app | Tech Lead | S | T7, T9 | done |
| T11 | One-shot override stays one-shot | app | Tech Lead | M | T5 | done |
| T12 | SettingsWindowController (singleton NSWindow) | wiring | Tech Lead | M | T5 | done |
| T13 | SettingsView | ui | Tech Lead | L | T9, T10, T11, T12 | done |
| T14 | Wire into composition root | wiring | Tech Lead | M | T3, T5, T7, T8, T12 | done |
| T15 | NFR benchmarks + scenario matrix + fault injection | tests | Tech Lead | L | T14 | done |

**Total:** 15 tasks, ~16–17 person-days (S≈0.5, M≈1, L≈2), fitting the `.size` M / 1–2 sprint budget.

## Known incomplete, despite `done` above (review 2026-08-22, F18; review round 2, G7; review round 4, F19)

`done` above means "the task's code + automated tests landed," not "every DoD line is checked."
Four DoD items were never actually met and cannot be silently carried as `done`:

- **T12** — "Manual click-through once merged" (window-level keyboard focus + no-Dock-icon check,
  `tasks/T12-settings-window-controller.md`), feeding spec §6's **Settings window first paint
  (≤200 ms)** row, still `unmeasured`.
- **T13** — "Manual VoiceOver pass once merged" (`tasks/T13-settings-view.md`), feeding spec §6's
  **Accessibility** row, still `unmeasured`.
- **T14** — "The app launches, opens settings, edits and commits a rhythm change, quits, and
  relaunches with the same rhythm offered back — against the real (non-mock) store"
  (`tasks/T14-wire-composition-root.md`), still unrun manually. T14's OTHER DoD line — the
  repo-wide single-container check — is only PARTIALLY closed: `AppComposition.makeStores(from:)`
  plus `CompositionSettingsWiringTests.makeStoresSharesOnePhysicalContainer` (review round 4, F7)
  proves the function itself is single-container, but the one production call site that reaches it
  (`applicationDidFinishLaunching`, guarded off under `xcodebuild test`) is not itself mechanized —
  downgraded review round 5, NEW-8; tracked as debt in `sad.md` §11.
- **T15** — "Scenario matrix at 100% pass, enumerated explicitly (no sampling)"
  (`tasks/T15-nfr-scenario-matrix.md`). The interrupted axis genuinely is the full 6-state ×
  changed/unchanged cross-product (`SettingsRestoreMatrixTests`, 12/12), but the not-interrupted
  axis only exercises `.focus` — 1 of 6 states — via
  `SessionControllerSettingsForwardingTests`/`SessionControllerRestoredDifferencesTests`. Spec §7's
  KPI text was corrected to state this sampling honestly (review 2026-08-22), but F18's fix
  correcting `tracker.md` did not carry the correction through to T15 itself here.

Owner: Andrii R. Due: before the next ship of this feature (or explicitly re-deferred with a new
due date at that time) — not silently carried as `done`.
