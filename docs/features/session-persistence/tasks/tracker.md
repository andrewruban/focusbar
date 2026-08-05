# Tracker — session-persistence

> Status of every task in the epic. `implement` updates `done` as it commits each task.
> States: `todo` · `in_progress` · `blocked` · `review` · `done`.

| # | Task | Layer | Owner | Estimate | Blocked by | Status |
|---|---|---|---|---|---|---|
| T1 | Enable App Sandbox entitlement | wiring | Tech Lead | S | — | done |
| T2 | Scaffold FocusData + promote SchemaV1 | migration | Tech Lead | M | — | done |
| T3 | Spike: measure SwiftData write latency | infra | Tech Lead | S | T2 | done |
| T4 | SessionStoring port protocol | ports | Tech Lead | S | — | done |
| T5 | SessionStore (SwiftData impl) | infra | Tech Lead | L | T2, T3, T4 | done |
| T6 | Coordinator: transition-write path | app | Tech Lead | M | T4 | done |
| T7 | Coordinator: restore + damaged history | app | Tech Lead | L | T6, T5 | done |
| T8 | Coordinator: wake realignment | app | Tech Lead | M | T7 | done |
| T9 | Coordinator: cancel + exit flush | app | Tech Lead | M | T8 | done |
| T10 | Coordinator: write-failure counting | app | Tech Lead | M | T9 | done |
| T11 | Wire into composition root | wiring | Tech Lead | S | T10, T5 | done |
| T12 | UI: pending-notice banner | ui | Tech Lead | M | T11 | done |
| T13 | Restore-matrix + crash-injection suite | tests | Tech Lead | L | T11 | done |

**Total:** 13 tasks, ~7–8 person-days.
