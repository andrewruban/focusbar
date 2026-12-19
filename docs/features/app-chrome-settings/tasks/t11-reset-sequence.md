---
id: T11
title: "Add LocalDataReset: refusals, confirmation counts, the fixed order and its outcomes"
layer: "app"
deps: ["T3", "T4", "T7", "T9", "T10"]
acs: ["AC-09", "AC-10", "AC-11", "AC-12", "AC-13", "AC-14", "AC-15", "AC-16"]
files_hint: ["App/FocusBar/AppChrome/LocalDataReset.swift", "App/FocusBarTests/LocalDataResetTests.swift", "App/FocusBarTests/LocalDataResetCompletenessTests.swift"]
owner: "Andrii R"
estimate: "L"
status: "todo"
---

# T11 — Add LocalDataReset: refusals, confirmation counts, the fixed order and its outcomes

## Why

One owner for the order of ADR-0003 and the re-seed list of ADR-0004.

## What

`LocalDataReset.request()` → refused (session in progress / not reachable / restore unfinished) or a confirmation with counts; `confirm()` → the ADR-0003 order; outcomes: refused, failed (nothing changed), done, done with open at login still on.

## Definition of Done

- [ ] Refusals before confirmation for each in-progress state, unreachable data and an unfinished restore
- [ ] A session in progress at confirmation refuses; one recorded meanwhile is removed
- [ ] Store failure: every row, every preference and open at login unchanged; latch released
- [ ] Success: the store empty, FocusBar's preferences equal a fresh install after its first launch, timer idle, default rhythm, Dock off, default format, open at login off
- [ ] Login unregister refused: done, with the separate message
- [ ] `make vet && make test` green
