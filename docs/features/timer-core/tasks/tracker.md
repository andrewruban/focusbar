# Tracker — timer-core

> Status of every task in the epic. `implement` updates `done` as it commits each task.
> States: `todo` · `in_progress` · `blocked` · `review` · `done`.

| # | Task | Layer | Owner | Estimate | Blocked by | Status |
|---|---|---|---|---|---|---|
| T1 | Observable state value types | domain | Lib owner (FocusCore) | S | — | done |
| T2 | Record/input/error value types | domain | Lib owner (FocusCore) | S | — | done |
| T3 | Engine-owned `Snapshot` + schema version | domain | Lib owner (FocusCore) | S | T1, T2 | done |
| T4 | Controllable test `Clock` + builders | tests | Lib owner (FocusCore) | S | T3 | done |
| T5 | `TimerEngine` skeleton + latching | app | Lib owner (FocusCore) | M | T4 | done |
| T6 | `start` + `cancel` + guards | app | Lib owner (FocusCore) | M | T5 | done |
| T7 | `tick` advance + overtime + break completion | app | Lib owner (FocusCore) | L | T5 | todo |
| T8 | `pause` + `resume` | app | Lib owner (FocusCore) | S | T5 | todo |
| T9 | Overtime terminals + early end | app | Lib owner (FocusCore) | M | T7 | todo |
| T10 | Cycle sequencing + `startNext` + auto-start | app | Lib owner (FocusCore) | M | T7, T9 | todo |
| T11 | `reconcile` restore contract | app | Lib owner (FocusCore) | L | T3, T7 | todo |
| T12 | KPI test suites (transitions, property, restore) | tests | Lib owner (FocusCore) | M | T10, T11 | todo |

**Total:** 12 tasks, ~11 person-days.
