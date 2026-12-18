---
id: T2
title: "Add the WorklogReading port and the WorklogStore day read"
layer: "infra"
deps: ["T1"]
acs: ["AC-02", "AC-13"]
files_hint: ["Packages/FocusData/Sources/FocusData/WorklogReading.swift", "Packages/FocusData/Sources/FocusData/WorklogStore.swift", "Packages/FocusData/Tests/FocusDataTests/WorklogStoreDayReadTests.swift", "Packages/FocusData/Tests/FocusDataTests/Support/Builders.swift"]
owner: "Andrii R"
estimate: "M"
status: "done"
---

# T2 — Add the WorklogReading port and the WorklogStore day read

## Why

The Today view needs a recorded time, an intent and a note per session, which no existing port returns ([adr/0001](../adr/0001-read-the-day-through-a-dedicated-worklog-reading-port.md); [sad §6](../sad.md), "Today shows an empty or an incomplete day").

## What

`WorklogEntry`, `WorklogDayRead`, the `WorklogReading` port (`entries(recordedFrom:before:)`) and the `WorklogStore` actor over the shared `ModelContainer`. Builders `makeStoredFocusSession` and `makeWorklogDayStore`.

## Definition of Done

- [ ] Interval edges: a session at exactly the start is returned, at exactly the end is not
- [ ] A skipped note (row with no text) and a missing note row both read as no note
- [ ] A damaged row inside the interval is left out and counted; one outside is neither returned nor counted
- [ ] `FocusCore` is not touched
- [ ] `make vet && make test` green

## Notes

Read-only. Shares `WorklogStore.swift` with T3 — same lane.
