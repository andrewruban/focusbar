---
id: T7
title: "Give the coordinator the day read, its completeness judgement and the preference read and write"
layer: "app"
deps: ["T2", "T3"]
acs: ["AC-12", "AC-13", "AC-16"]
files_hint: ["App/FocusBar/Session/SessionPersistenceCoordinator.swift", "App/FocusBar/FocusBarApp.swift", "App/FocusBarTests/SessionPersistenceWorklogReadTests.swift", "App/FocusBarTests/SessionPersistenceWorklogPreferenceTests.swift", "App/FocusBarTests/Support/"]
owner: "Andrii R"
estimate: "L"
status: "todo"
---

# T7 — Give the coordinator the day read, its completeness judgement and the preference read and write

## Why

The coordinator is the only path to the store and already knows what a read cannot ([adr/0002](../adr/0002-let-the-coordinator-read-the-day-and-judge-its-completeness.md)).

## What

`readWorklogDay(from:before:) -> WorklogDayOutcome`, `WorklogIncompleteness`, the in-memory time of the last failed completed-focus write, `loadOvertimeCountsAsFocus` / `saveOvertimeCountsAsFocus` through `performEnrichmentWrite`. Two new required initialiser parameters — the worklog store and the `Clock` — with `AppComposition.makePersistence` and every test call site updated in the same commit.

## Definition of Done

- [ ] Damaged row inside the window, store not durable, unsaved completion inside the window: each raises its reason; none raises nothing
- [ ] An unsaved completion outside the requested window does not raise it
- [ ] A throwing read returns `.failed`, never an empty day
- [ ] A failed preference save is counted and raises the existing enrichment notice; the stored value stays in effect
- [ ] The existing coordinator suites still pass; doc comments in the touched symbols re-read and corrected
- [ ] `make vet && make test` green

## Notes

Compile-coupled: the initialiser change breaks every construction site, so composition and test support change here. Match the file's comment density (CLAUDE.md). Same lane as T8.
