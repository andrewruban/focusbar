---
id: T13
title: "Prove the flows through composition and the spec §6 budgets"
layer: "tests"
deps: ["T12"]
acs: ["AC-04", "AC-05", "AC-06", "AC-07", "AC-08", "AC-09", "AC-12", "AC-17"]
files_hint: ["App/FocusBarTests/AppChromeFlowTests.swift", "App/FocusBarTests/AppChromeBudgetTests.swift"]
owner: "Andrii R"
estimate: "M"
status: "todo"
---

# T13 — Prove the flows through composition and the spec §6 budgets

## Why

The per-task gates prove the parts; this proves they are wired.

## What

Flow tests through `AppComposition`; counting doubles around the popover-open path; the presentation switch read back in the test host.

## Definition of Done

- [ ] Reset through the composed objects against an on-disk store
- [ ] Popover open: 0 extra reads, 0 login queries
- [ ] Format change ≤ 1 s; Dock switch applied before return
- [ ] `make vet && make test` green; CI green

## Notes

The Dock appearing and a real login are manual (spec §6) and are reported as such.
