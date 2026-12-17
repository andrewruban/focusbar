# Tracker — today-worklog

> Status of every task in the epic. `implement` updates `done` as it commits each task.
> States: `todo` · `in_progress` · `blocked` · `review` · `done`.

| # | Task | Layer | Owner | Estimate | Blocked by | Status |
|---|---|---|---|---|---|---|
| T1 | Promote SchemaV4 with StoredWorklogPreference | migration | Andrii R | S | — | done |
| T2 | Add the WorklogReading port and the WorklogStore day read | infra | Andrii R | M | T1 | todo |
| T3 | Add the WorklogPreferenceStoring port and its WorklogStore implementation | infra | Andrii R | S | T2 | todo |
| T4 | Add DayWindow: today's half-open interval and the next boundary | domain | Andrii R | S | — | todo |
| T5 | Add WorklogDay values and WorklogAggregator | domain | Andrii R | M | T2 | todo |
| T6 | Add WorklogFormatter with the fixed Markdown grammar and escaping | domain | Andrii R | M | T5 | todo |
| T7 | Give the coordinator the day read, its completeness judgement and the preference read and write | app | Andrii R | L | T2, T3 | todo |
| T8 | Publish storeRevision from the coordinator | app | Andrii R | S | T7 | todo |
| T9 | Add Pasteboarding and TodayModel: load states and copy | app | Andrii R | M | T4, T6, T7 | todo |
| T10 | Make TodayModel follow the store and the day boundary | app | Andrii R | M | T8, T9 | todo |
| T11 | Add TodayView: summary, session list, statements and copy control | ui | Andrii R | M | T9 | todo |
| T12 | Add the Timer | Today switch to PopoverView and wire TodayModel | ui | Andrii R | M | T10, T11 | todo |
| T13 | Add the Worklog settings section with the overtime-as-focus toggle | ui | Andrii R | S | T7 | todo |
| T14 | Prove the flows through the hosted popover and the spec §6 budgets | tests | Andrii R | M | T12, T13 | todo |
| T15 | Update the README and roadmap for the Today view and worklog | docs | Andrii R | S | T14 | todo |

**Total:** 15 tasks, ~12 person-days.
