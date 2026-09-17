# Tracker — session-flow

> Status of every task in the epic. `implement` updates `done` as it commits each task.
> States: `todo` · `in_progress` · `blocked` · `review` · `done`.

| # | Task | Layer | Owner | Estimate | Blocked by | Status |
|---|---|---|---|---|---|---|
| T1 | Promote SchemaV3 | migration | Andrii R | S | — | todo |
| T2 | SessionEnrichmentStoring + adapter | infra | Andrii R | M | T1 | todo |
| T3 | FocusData tests | tests | Andrii R | M | T2 | todo |
| T4 | NotificationManager: delivery + permission | infra | Andrii R | M | — | todo |
| T5 | NotificationManager: staleness + collision | app | Andrii R | M | T4 | todo |
| T6 | SoundPlayer | infra | Andrii R | S | T2 | todo |
| T7 | Coordinator sole-owner + fan-out | app | Andrii R | M | — | todo |
| T8 | Coordinator dispatcher tests | tests | Andrii R | S | T7 | todo |
| T9 | Autocomplete UI | ui | Andrii R | M | T2 | todo |
| T10 | Note-prompt UI | ui | Andrii R | M | T2 | todo |
| T11 | History removal UI | ui | Andrii R | S | T2 | todo |
| T12 | Notifications & Sound settings | ui | Andrii R | S | T4, T6 | todo |
| T13 | Chained-intent inheritance | app | Andrii R | M | — | todo |
| T14 | Composition root wiring | wiring | Andrii R | M | T1, T2, T4, T6, T7 | todo |
| T15 | Integration tests | tests | Andrii R | L | T14 | todo |
| T16 | Docs | docs | Andrii R | S | T14 | todo |

**Total:** 16 tasks, ~9–11 person-days (5×S ≈ 2.5d, 9×M ≈ 6–9d, 1×L ≈ 1.5–2d — solo pace, no parallelism discount taken).
