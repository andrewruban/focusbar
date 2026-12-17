# Epic — today-worklog

> **Spec:** [spec.md](../spec.md) · **Design:** [sad.md](../sad.md) · **Data model:** [data-model.md](../data-model.md) · **API:** [skipped — no external interface](../contracts/api-sync-report.md) · **Test plan:** [test-plan.md](../test-plan.md) · **ADRs:** [adr/](../adr/)

## Goal

Ship the Today side of the popover — the day's focus figures and sessions as stored — and a copy
action that puts the same day on the clipboard as deterministic Markdown, with a setting for whether
overtime counts as focus time (spec §2). The view says so when it could not read the whole day, and
it costs the timer nothing.

## Scope

- **In:** `Packages/FocusData` (SchemaV4, `WorklogStore` and its two ports), `App/FocusBar/Today/`,
  the popover switch, the coordinator's read side and revision counter, one settings section.
- **Out:** breaks in the worklog, any day but today, editing or correcting stored sessions, export
  to a file, and `Packages/FocusCore`, which is not touched (spec §3).

## Task map

```mermaid
flowchart LR
    T1["T1 migration"]
    T2["T2 infra"]
    T3["T3 infra"]
    T4["T4 domain"]
    T5["T5 domain"]
    T6["T6 domain"]
    T7["T7 app"]
    T8["T8 app"]
    T9["T9 app"]
    T10["T10 app"]
    T11["T11 ui"]
    T12["T12 ui"]
    T13["T13 ui"]
    T14["T14 tests"]
    T15["T15 docs"]
    T1 --> T2
    T2 --> T3
    T2 --> T5
    T5 --> T6
    T2 --> T7
    T3 --> T7
    T7 --> T8
    T4 --> T9
    T6 --> T9
    T7 --> T9
    T8 --> T10
    T9 --> T10
    T9 --> T11
    T10 --> T12
    T11 --> T12
    T7 --> T13
    T12 --> T14
    T13 --> T14
    T14 --> T15
```

Parallel from the start: T1 and T4. After T7: T8, T9 and T13 on separate branches. T5 and T6 run
beside T3 and T7.

## Tasks

See [tracker.md](./tracker.md) for status. Machine contract: [tasks.json](../tasks.json).

| # | Task | Layer | Blocked by | DoD (short) |
|---|---|---|---|---|
| T1 | [Promote SchemaV4 with StoredWorklogPreference](./t1-schema-v4.md) | migration | — | an on-disk store written at SchemaV3 opens at SchemaV4 with every session, note, setting and sound-preference row intact, and the package suite passes |
| T2 | [Add the WorklogReading port and the WorklogStore day read](./t2-worklog-reading-store.md) | infra | T1 | against a real container the day read returns exactly the sessions recorded in a half-open interval, oldest first, joined with their notes, and counts a damaged row only when it lies inside the interval |
| T3 | [Add the WorklogPreferenceStoring port and its WorklogStore implementation](./t3-worklog-preference-store.md) | infra | T2 | a store with no preference row reads as on, a saved value survives closing and reopening an on-disk store, and repeated saves leave exactly one row |
| T4 | [Add DayWindow: today's half-open interval and the next boundary](./t4-day-window.md) | domain | — | unit tests with an injected clock and calendar show a correct half-open window on an ordinary day, on both DST transition days and after a time-zone change |
| T5 | [Add WorklogDay values and WorklogAggregator](./t5-worklog-aggregator.md) | domain | T2 | unit tests over the shared mixed-day fixture show every figure, count, rounding rule and blank-handling rule of spec AC-01, AC-06, AC-07, AC-14 and AC-15 in both settings |
| T6 | [Add WorklogFormatter with the fixed Markdown grammar and escaping](./t6-worklog-formatter.md) | domain | T5 | a snapshot test pins the worklog byte for byte and is identical under three region settings, and a table-driven test covers every escaped character and every web-address rule of ADR-0006 |
| T7 | [Give the coordinator the day read, its completeness judgement and the preference read and write](./t7-coordinator-worklog-read.md) | app | T2, T3 | coordinator tests show a loaded day with each of the three incompleteness reasons and with none, a failed read as its own outcome, and a preference write that is counted and noticed when it fails |
| T8 | [Publish storeRevision from the coordinator](./t8-store-revision.md) | app | T7 | one test per site shows storeRevision advancing after a landed completed-focus record, a landed title write, a saved note, a saved preference and a failed completed-focus record, and not advancing otherwise |
| T9 | [Add Pasteboarding and TodayModel: load states and copy](./t9-today-model-load-copy.md) | app | T4, T6, T7 | model tests show the not-loaded, loaded and failed states, and a copy that re-reads first, writes only a non-empty successfully read day, and reports success only when the pasteboard accepted the text |
| T10 | [Make TodayModel follow the store and the day boundary](./t10-today-model-refresh.md) | app | T8, T9 | with an injected clock and sleeper the model re-reads on a storeRevision change and at the next local midnight only while showing, and ends on the latest stored state |
| T11 | [Add TodayView: summary, session list, statements and copy control](./t11-today-view.md) | ui | T9 | the hosted view renders the four figures and one line per session from the formatter's strings, shows the right statement in each state, keeps summary and copy outside the scroll region, and offers no selectable list text |
| T12 | [Add the Timer | Today switch to PopoverView and wire TodayModel](./t12-popover-side-switch.md) | ui | T10, T11 | the popover opens on the Timer side every time, the banner and note prompt render and work above the switch on both sides, and switching sides during a running focus or break leaves controller state and menu-bar title unchanged |
| T13 | [Add the Worklog settings section with the overtime-as-focus toggle](./t13-worklog-settings.md) | ui | T7 | the hosted toggle shows the stored value, a change reaches the coordinator, and a failed save leaves the toggle on the stored value |
| T14 | [Prove the flows through the hosted popover and the spec §6 budgets](./t14-flows-and-budgets.md) | tests | T12, T13 | tests drive seed, switch, copy and setting change through the real composition against an ephemeral store, the three latency budgets are asserted on an on-disk store of 1 500 sessions, and a source check finds one pasteboard user and no file or network egress in the feature |
| T15 | [Update the README and roadmap for the Today view and worklog](./t15-docs.md) | docs | T14 | the README describes the Today side, the copy action and the setting as built, and no document claims behaviour a test does not back |

## Risks / Hard rules

- `FocusCore` gains no storage dependency and its public API does not change.
- Every store access goes through `SessionPersistenceCoordinator`; `TodayModel` and the settings
  model hold no store.
- No existing `@Model` type is edited — the schema versions share live classes.
- Only the copy action writes to the pasteboard; nothing is written to a file or sent anywhere.
- The gate is `make vet && make test`, never the package suite alone.
- Tests of the Today feature read no machine clock, zone, region or pasteboard.
- Cite by symbol, not line number; a comment states only what a test or a named call site backs.
