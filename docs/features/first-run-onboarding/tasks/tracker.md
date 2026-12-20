# Tracker — first-run-onboarding

> Status of every task in the epic. `implement` updates `done` as it commits each task.
> States: `todo` · `in_progress` · `blocked` · `review` · `done`.

| # | Task | Layer | Owner | Estimate | Blocked by | Status |
|---|---|---|---|---|---|---|
| T1 | Add holdsAnyRecord to the reset port, LocalDataStore and the coordinator | infra | Andrii R | S | — | done |
| T2 | Add the first-launch facts and rule, the welcome record and the preference presence check | domain | Andrii R | M | — | done |
| T3 | Add the permission state and the welcome's request to NotificationManager | app | Andrii R | S | — | done |
| T4 | Add WelcomeModel: opening snapshot, Start and Skip through the settings owners | app | Andrii R | M | — | done |
| T5 | Add the login rule, the rhythm outcome, the session line and the notification row to WelcomeModel | app | Andrii R | M | T3, T4 | done |
| T6 | Add WelcomeView: one page, labelled controls, Return and Escape | ui | Andrii R | M | T5 | done |
| T7 | Add WelcomeWindowController: fitted window, close as Skip, show and bring to front | ui | Andrii R | S | T6 | done |
| T8 | Add the welcome activation target and WelcomePresenter | app | Andrii R | M | T1, T2, T4, T5 | done |
| T9 | Call back once a successful reset's outcome message is dismissed | app | Andrii R | S | — | done |
| T10 | Wire the presenter into the launch, the reset and activation routing | wiring | Andrii R | M | T7, T8, T9 | done |
| T11 | Write the welcome user guide, the changelog entry and the roadmap status | docs | Andrii R | S | T10 | done |

**Total:** 11 tasks, ~9 person-days.
