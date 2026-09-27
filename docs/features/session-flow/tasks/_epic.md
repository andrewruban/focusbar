# Epic — session-flow

> **Spec:** [spec.md](../spec.md) · **Design:** [sad.md](../sad.md) · **Data model:** [data-model.md](../data-model.md) · **API:** N/A — no external interface ([api-sync-report.md](../contracts/api-sync-report.md)) · **ADRs:** [adr/](../adr/)

## Goal

Ship Month 4 (`v0.4.0`): actionable end-of-session notifications, calm app-played sound with a
mute, focus-intent autocomplete over a capped local history, and a skippable post-session note —
all on top of the frozen `TimerEngine`, with zero engine API changes (spec §2 Goals).

## Scope

- **In:** `FocusData` (SchemaV3 + `SessionEnrichmentStore`), `App/FocusBar/Notifications/`,
  `App/FocusBar/Sound/`, the coordinator's observer fan-out, the popover/settings UI surfaces, the
  composition root wiring.
- **Out:** custom/bundled sound assets, a first-run onboarding screen, cross-device sync, any
  `TimerEngine`/`FocusSession` change (spec §3 Non-goals).

## Task map

```mermaid
flowchart LR
    T1[T1 migration] --> T2[T2 infra]
    T2 --> T3[T3 tests]
    T2 --> T6[T6 infra]
    T2 --> T9[T9 ui]
    T2 --> T10[T10 ui]
    T2 --> T11[T11 ui]
    T4[T4 infra] --> T5[T5 app]
    T4 --> T12[T12 ui]
    T6 --> T12
    T7[T7 app] --> T8[T8 tests]
    T1 --> T14[T14 wiring]
    T2 --> T14
    T4 --> T14
    T6 --> T14
    T7 --> T14
    T14 --> T15[T15 tests]
    T14 --> T16[T16 docs]
    T13[T13 app]
```

## Tasks

See [tracker.md](./tracker.md) for status. Machine contract: [tasks.json](../tasks.json).

| # | Task | Layer | Blocked by | DoD (short) |
|---|---|---|---|---|
| T1 | Promote SchemaV3 | migration | — | SchemaV2→V3 migration applies cleanly |
| T2 | SessionEnrichmentStoring + adapter | infra | T1 | note/history/mute CRUD proven against the real container |
| T3 | FocusData tests | tests | T2 | 20-cap/dedup, note-survives-reconcile, per-item removal proven |
| T4 | NotificationManager: delivery + permission | infra | — | permission checked fresh per attempt, never cached |
| T5 | NotificationManager: staleness + collision | app | T4 | stale tap = no-op; auto-chained = informational only |
| T6 | SoundPlayer | infra | T2 | plays independently of permission; honors mute |
| T7 | Coordinator sole-owner + fan-out | app | — | two observers fire post-write, neither displaces the other |
| T8 | Coordinator dispatcher tests | tests | T7 | regression net for the fan-out mechanism |
| T9 | Autocomplete UI | ui | T2 | ≤5 prefix matches after 1+ char, empty field shows nothing |
| T10 | Note-prompt UI | ui | T2 | oldest-unresolved-first, skip permanent, never steals focus |
| T11 | History removal UI | ui | T2 | per-item "×" removes only that entry |
| T12 | Notifications & Sound settings | ui | T4, T6 | mute round-trips; permission notice shown |
| T13 | Chained-intent inheritance | app | — | inherited intent shown, unedited, no recency bump |
| T14 | Composition root wiring | wiring | T1, T2, T4, T6, T7 | signed build resolves SchemaV3, observers registered |
| T15 | Integration tests | tests | T14 | AC-06..AC-11 proven against the real composition root |
| T16 | Docs | docs | T14 | user-guide + troubleshooting written |

## Risks / Hard rules

- **CLAUDE.md:** all store writes go through `SessionPersistenceCoordinator` — T2/T14 must not open
  a second `ModelContainer` or write path.
- **sad.md §2 hard constraint:** SchemaV3 (T1) adds only new `@Model` types — never a column on
  `StoredSettings`/`StoredFocusSession`/`StoredLiveSnapshot`.
- **sad.md §11 risk:** the App Sandbox entitlement question for `UNUserNotifications`/`NSSound` is
  unverified — T4/T6/T14 must confirm against a real signed build (`make run`) before assuming no
  `project.yml` change is needed.
- **The gate (CLAUDE.md):** `make vet && make test` — packages *and* app bundle — before anything
  ships. T15 is not optional.
