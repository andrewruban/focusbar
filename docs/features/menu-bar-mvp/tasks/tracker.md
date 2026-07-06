# Tracker — menu-bar-mvp

> Status of every task in the epic. `implement` updates `done` as it commits each task.
> States: `todo` · `in_progress` · `blocked` · `review` · `done`.

| # | Task | Layer | Owner | Estimate | Blocked by | Status |
|---|---|---|---|---|---|---|
| T1 | Scaffold the FocusBar app target + composition root | wiring | Tech Lead | M | — | todo |
| T2 | SessionController: host engine, expose state, build AppSettings | app | Tech Lead | M | T1 | todo |
| T3 | Tick loop gated on counting states | app | Tech Lead | S | T2 | todo |
| T4 | State-valid action set derivation | app | Tech Lead | S | T2 | todo |
| T5 | TitleFormatter: state → attributed title | ui | Tech Lead | S | T2 | todo |
| T6 | MenuBarController: NSStatusItem + NSPopover host | ui | Tech Lead | M | T1, T5 | todo |
| T7 | FocusPickerView: ephemeral picker + input guard | ui | Tech Lead | S | T2 | todo |
| T8 | PopoverView + ControlsView: valid controls, wire commands | ui | Tech Lead | M | T4, T7 | todo |
| T9 | Wire menu bar + popover into the composition root | wiring | Tech Lead | S | T3, T6, T8 | todo |
| T10 | Host-drive integration tests with an injected Clock | tests | Tech Lead | M | T3, T4, T5 | todo |

**Total:** 10 tasks, ~6–7 person-days.
