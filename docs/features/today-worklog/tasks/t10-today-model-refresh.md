---
id: T10
title: "Make TodayModel follow the store and the day boundary"
layer: "app"
deps: ["T8", "T9"]
acs: ["AC-04", "AC-05", "AC-08", "AC-16"]
files_hint: ["App/FocusBar/Today/TodayModel.swift", "App/FocusBarTests/TodayModelRefreshTests.swift"]
owner: "Andrii R"
estimate: "M"
status: "todo"
---

# T10 — Make TodayModel follow the store and the day boundary

## Why

[adr/0003](../adr/0003-publish-a-store-revision-counter-for-live-refresh.md); [sad §6](../sad.md), "A visible Today view follows the store" and "The day changes while Today is visible".

## What

Observation of `storeRevision`; the boundary wait; re-read on the day, clock and time-zone change notices; stopping all of it on hide.

## Definition of Done

- [ ] Saved focus, saved note, saved title and saved preference each appear without a new show
- [ ] A failed completed-focus save shows the statement and no line
- [ ] Boundary reached: new day shown; each of the three system notices causes one re-read
- [ ] Hidden: no reads, and a read finishing after hide is not applied
- [ ] A slow older read cannot overwrite a newer one
- [ ] `make vet && make test` green

## Notes

The timer is primary; `NSCalendarDayChanged` gives no timeliness guarantee.
