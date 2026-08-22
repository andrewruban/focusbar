# Tracker — settings-presets

> Status of every task in the epic. `implement` updates `done` as it commits each task.
> States: `todo` · `in_progress` · `blocked` · `review` · `done`.

| # | Task | Layer | Owner | Estimate | Blocked by | Status |
|---|---|---|---|---|---|---|
| T1 | Promote staged SchemaV2 into FocusData | migration | Tech Lead | S | — | todo |
| T2 | SettingsStoring port protocol | ports | Tech Lead | S | — | todo |
| T3 | SettingsStore (SwiftData impl) | infra | Tech Lead | M | T1, T2 | todo |
| T4 | Presets + validation + Custom derivation | domain | Tech Lead | M | — | todo |
| T5 | SettingsController (staged edits, commit-on-close) | app | Tech Lead | L | T2, T3, T4 | todo |
| T6 | Coordinator: settings write + own failure counter | app | Tech Lead | M | T3 | todo |
| T7 | Coordinator: settings restore + AC-04b fallback | app | Tech Lead | M | T6, T4 | todo |
| T8 | AC-11 misattribution fix | app | Tech Lead | S | T7, T1 | todo |
| T9 | Engine wiring + next-segment/next-boundary timing | app | Tech Lead | M | T5 | todo |
| T10 | Restored-session value diff | app | Tech Lead | S | T7, T9 | todo |
| T11 | One-shot override stays one-shot | app | Tech Lead | M | T5 | todo |
| T12 | SettingsWindowController (singleton NSWindow) | wiring | Tech Lead | M | T5 | todo |
| T13 | SettingsView | ui | Tech Lead | L | T9, T10, T11, T12 | todo |
| T14 | Wire into composition root | wiring | Tech Lead | M | T3, T5, T7, T8, T12 | todo |
| T15 | NFR benchmarks + scenario matrix + fault injection | tests | Tech Lead | L | T14 | todo |

**Total:** 15 tasks, ~16–17 person-days (S≈0.5, M≈1, L≈2), fitting the `.size` M / 1–2 sprint budget.
