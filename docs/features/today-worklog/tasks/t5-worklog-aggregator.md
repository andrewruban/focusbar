---
id: T5
title: "Add WorklogDay values and WorklogAggregator"
layer: "domain"
deps: ["T2"]
acs: ["AC-01", "AC-06", "AC-07", "AC-13", "AC-14", "AC-15"]
files_hint: ["App/FocusBar/Today/WorklogDay.swift", "App/FocusBar/Today/WorklogAggregator.swift", "App/FocusBarTests/WorklogAggregatorTests.swift", "App/FocusBarTests/Support/WorklogFixtures.swift"]
owner: "Andrii R"
estimate: "M"
status: "done"
---

# T5 — Add WorklogDay values and WorklogAggregator

## Why

All numbers are decided in one pure function ([adr/0005](../adr/0005-keep-aggregation-and-formatting-as-pure-app-layer-types.md); spec §8, rounding).

## What

`WorklogLine`, `WorklogSummary`, `WorklogDay`; `WorklogAggregator` from entries + setting + incompleteness. The shared mixed-day fixture used by T6 and T11.

## Definition of Done

- [ ] Counts use exact durations; a session is a pomodoro when actual ≥ planned
- [ ] Whole minutes, half up; each total is the sum of the shown line values
- [ ] Setting off: focus time equals the sum of focus portions; overtime total identical in both settings; toggling back restores the total
- [ ] Blank-only intent or note is absent; surrounding blank space trimmed; zero-minute sessions kept
- [ ] Before rounding, 0 discrepancies against stored durations (spec §6 aggregation row)
- [ ] `make vet && make test` green

## Notes

No store, clock or view inside. Depends on T2 only for the `WorklogEntry` type.
