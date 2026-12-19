# Tracker — app-chrome-settings

> Status of every task in the epic. `implement` updates `done` as it commits each task.
> States: `todo` · `in_progress` · `blocked` · `review` · `done`.

| # | Task | Layer | Owner | Estimate | Blocked by | Status |
|---|---|---|---|---|---|---|
| T1 | Add the LocalDataResetting port and LocalDataStore: counts and one-transaction removal | infra | Andrii R | M | — | done |
| T2 | Add MenuBarTitleFormat to TitleFormatter and a format-independent accessibility value | domain | Andrii R | S | — | done |
| T3 | Add AppChromePreferenceStoring and its preferences-domain adapter | infra | Andrii R | S | T2 | todo |
| T4 | Add LoginItemControlling, LoginItemState and the system adapter | infra | Andrii R | S | — | done |
| T5 | Add PresentationApplying and the reopen / switch-in rule | infra | Andrii R | S | — | done |
| T6 | Draw the menu bar in the chosen format and apply the stored presentation at launch | app | Andrii R | M | T2, T3, T5 | todo |
| T7 | Add AppChromeSettingsModel: format, Dock icon and open at login | app | Andrii R | M | T3, T4, T5 | todo |
| T8 | Add the start latch to SessionController | app | Andrii R | S | — | todo |
| T9 | Give the coordinator the reset: reachability, counts, removal, latch modes and its own first-launch reset | app | Andrii R | L | T1, T8 | todo |
| T10 | Add resetToFirstLaunch to the settings, sound, worklog and note-prompt models | app | Andrii R | M | T3 | todo |
| T11 | Add LocalDataReset: refusals, confirmation counts, the fixed order and its outcomes | app | Andrii R | L | T3, T4, T7, T9, T10 | todo |
| T12 | Add the App section, the reset alerts, and wire them into the settings window | ui | Andrii R | M | T6, T7, T11 | todo |
| T13 | Prove the flows through composition and the spec §6 budgets | tests | Andrii R | M | T12 | todo |
| T14 | Write the app-settings user guide and update the README and roadmap | docs | Andrii R | S | T13 | todo |

**Total:** 14 tasks, ~13 person-days.
