# Epic — settings-presets

> **Spec:** [spec.md](../spec.md) · **Design:** [sad.md](../sad.md) · **Data model:** [data-model.md](../data-model.md) · **API:** N/A — no external interface, `target_surfaces: [desktop-app]` · **ADRs:** [adr/](../adr/)

## Goal

Give the Engineer a durable working rhythm: three named presets (Deep Work default, Classic, Sprint)
plus tunable rhythm settings, edited in the app's first real window, surviving quit/relaunch exactly
like session history already does — the Month 3 roadmap milestone (spec §2).

## Scope

- **In:** `Packages/FocusCore` (new `SettingsStoring` port only — no change to the frozen engine),
  `Packages/FocusData` (new `SettingsStore` adapter + `SchemaV2`), `App/FocusBar/Settings/` (new
  module: controller, window controller, view), the extended `SessionPersistenceCoordinator`
  (ADR-0002), the AC-11 misattribution fix, and the full NFR/scenario-matrix evidence suite.
- **Out (spec §3):** focus-intent capture / recent-task autocomplete (Month 4); a preset builder or
  user-named profiles; app-chrome/notification settings; "reset local data."

## Task map

```mermaid
flowchart LR
    T1[T1 migration — promote SchemaV2]
    T2[T2 ports — SettingsStoring]
    T4[T4 domain — presets + validation]
    T1 --> T3[T3 infra — SettingsStore]
    T2 --> T3
    T2 --> T5[T5 app — SettingsController]
    T3 --> T5
    T4 --> T5
    T3 --> T6[T6 app — coordinator write path]
    T6 --> T7[T7 app — coordinator restore + fallback]
    T4 --> T7
    T7 --> T8[T8 app — AC-11 fix]
    T1 --> T8
    T5 --> T9[T9 app — engine wiring + timing]
    T7 --> T10[T10 app — restored-session diff]
    T9 --> T10
    T5 --> T11[T11 app — one-shot override]
    T5 --> T12[T12 wiring — settings window]
    T9 --> T13[T13 ui — SettingsView]
    T10 --> T13
    T11 --> T13
    T12 --> T13
    T3 --> T14[T14 wiring — composition root]
    T5 --> T14
    T7 --> T14
    T8 --> T14
    T12 --> T14
    T14 --> T15[T15 tests — NFR + scenario matrix]
```

## Tasks

See [tracker.md](./tracker.md) for status. Machine contract: [tasks.json](../tasks.json).

| # | Task | Layer | Blocked by | DoD (short) |
|---|---|---|---|---|
| T1 | Promote staged SchemaV2 | migration | — | Package builds; one migration plan, `.lightweight` stage |
| T2 | SettingsStoring port protocol | ports | — | Compiles in FocusCore, no SwiftData import |
| T3 | SettingsStore (SwiftData impl) | infra | T1, T2 | AC-04b per-field validation proven in-memory |
| T4 | Presets + validation + Custom derivation | domain | — | AC-01/03/04/05 rules pinned |
| T5 | SettingsController (staged edits, commit-on-close) | app | T2, T3, T4 | AC-01/02/05 proven against a mock store |
| T6 | Coordinator: settings write + own failure counter | app | T3 | AC-10 counter independent of session's |
| T7 | Coordinator: settings restore + AC-04b fallback | app | T6, T4 | AC-02/04b proven against a real store |
| T8 | AC-11 misattribution fix | app | T7, T1 | Distinct history-unavailable notice |
| T9 | Engine wiring + next-segment/next-boundary timing | app | T5 | AC-06/07 timing distinct and correct |
| T10 | Restored-session value diff | app | T7, T9 | AC-09 diff excludes auto-start |
| T11 | One-shot override stays one-shot | app | T5 | AC-08 override never persists |
| T12 | SettingsWindowController (singleton NSWindow) | wiring | T5 | AC-01b singleton + keyboard focus |
| T13 | SettingsView | ui | T9, T10, T11, T12 | AC-01/03/04/05/06/07/09 rendered |
| T14 | Wire into composition root | wiring | T3, T5, T7, T8, T12 | AC-02/12 proven end-to-end |
| T15 | NFR benchmarks + scenario matrix + fault injection | tests | T14 | §6/§7/§10 budgets measured, 100% matrix |

## Risks / Hard rules

- **`FocusCore`'s public API is frozen** (`CLAUDE.md`) — no task may modify
  `Packages/FocusCore/Sources/FocusCore/Engine/` or `Model/`; only `Ports/SettingsStoring.swift` (T2)
  and an additive `PendingNotice` case (T8) are new surface in that package.
- **`SessionPersistenceCoordinator` is the only path to the store** (`CLAUDE.md`, ADR-0002) — T6/T7/T8
  must not introduce a second write path for settings; a write that bypasses the coordinator is a
  failure nothing counts.
- **Settings failures never share the session consecutive-failure counter** (ADR-0002, closing spec §8
  OQ-1) — T6 must keep the two counters structurally independent, not just reset-independent.
- **Window-level keyboard focus + no-Dock-icon activation is unverified territory** (sad.md §11 top
  risk) — T12's manual click-through + T13's VoiceOver pass are DoD items, not optional polish.
- **A failed `SchemaV1`→`V2` migration must be reported, never hang silently** (sad.md §11 accepted
  debt, spec §6) — T8 and T15 both gate on this.
