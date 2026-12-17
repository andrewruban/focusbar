---
id: T4
title: "Add DayWindow: today's half-open interval and the next boundary"
layer: "domain"
deps: []
acs: ["AC-02", "AC-05"]
files_hint: ["App/FocusBar/Today/DayWindow.swift", "App/FocusBarTests/DayWindowTests.swift"]
owner: "Andrii R"
estimate: "S"
status: "todo"
---

# T4 — Add DayWindow: today's half-open interval and the next boundary

## Why

One place turns "now" into a day ([sad §5](../sad.md)); spec §6 day-attribution row.

## What

A pure value built from `Clock.now` and a `Calendar`: start of day, start of next day.

## Definition of Done

- [ ] 23-hour and 25-hour days come from the calendar, not from adding 24 hours
- [ ] The next boundary equals the next window's start
- [ ] No use of the machine's clock, zone or region in tests
- [ ] `make vet && make test` green

## Notes

Can start in parallel with T1.
