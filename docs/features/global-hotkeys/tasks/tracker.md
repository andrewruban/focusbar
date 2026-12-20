# Tracker — global-hotkeys

> Status of every task in the epic. `implement` updates `done` as it commits each task.
> States: `todo` · `in_progress` · `blocked` · `review` · `done`.

| # | Task | Layer | Owner | Estimate | Blocked by | Status |
|---|---|---|---|---|---|---|
| T1 | Add GlobalShortcut and the pure ShortcutPressFilter | domain | Andrii R | S | — | done |
| T2 | Add StateChangeOrigin.shortcut with exhaustive consumers | app | Andrii R | M | — | done |
| T3 | Add an observable segmentGeneration to SessionController | app | Andrii R | S | T2 | done |
| T4 | Add ShortcutPressInterpreter and ShortcutCommand | domain | Andrii R | M | T1 | done |
| T5 | Add the GlobalShortcutRegistering port, its recording double and the system hot-key adapter | ports | Andrii R | M | T1 | done |
| T6 | Add KeyLabelProviding and the Latin-layout adapter | ports | Andrii R | S | T1 | done |
| T7 | Add the ShortcutConfirmation model and the non-activating panel | ui | Andrii R | M | — | todo |
| T8 | Add awaitWakeSettled and the history-unavailable fact to the coordinator | app | Andrii R | S | T2 | todo |
| T9 | Add GlobalShortcutController: queue, interpreter, registrar, draft and status | app | Andrii R | L | T2, T3, T4, T5, T6, T7, T8 | todo |
| T10 | Add the shortcuts settings section and the preference key | ui | Andrii R | M | T9 | todo |
| T11 | Name the combinations in the popover controls' help text | ui | Andrii R | S | T9 | todo |
| T12 | Wire the shortcuts after the launch restore, release them at quit, re-apply after a reset | wiring | Andrii R | M | T9, T10, T11 | todo |
| T13 | Write the shortcuts user guide and correct the architecture map | docs | Andrii R | S | T12 | todo |

**Total:** 13 tasks, ~12 person-days.
