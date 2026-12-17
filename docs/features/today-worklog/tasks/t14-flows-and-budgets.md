---
id: T14
title: "Prove the flows through the hosted popover and the spec §6 budgets"
layer: "tests"
deps: ["T12", "T13"]
acs: ["AC-01", "AC-04", "AC-09", "AC-10", "AC-16", "AC-17"]
files_hint: ["App/FocusBarTests/TodayWorklogFlowTests.swift", "App/FocusBarTests/TodayWorklogBudgetTests.swift", "App/FocusBarTests/TodayWorklogEgressTests.swift"]
owner: "Andrii R"
estimate: "M"
status: "done"
---

# T14 — Prove the flows through the hosted popover and the spec §6 budgets

## Why

[test-plan.md](../test-plan.md), e2e-through-UI and load rows; spec §6.

## What

End-to-end flow tests, the benchmarks (one warm-up, p95 over at least 20), and the egress check.

## Definition of Done

- [ ] A real click on the copy control delivers the snapshot text for the seeded day
- [ ] A focus completed through the real controller appears on a visible Today side
- [ ] Changing the setting through the settings model changes a visible Today side
- [ ] Today ready ≤ 100 ms p95 and copy ≤ 100 ms p95
- [ ] Egress check passes and fails when a second pasteboard use is added (mutation noted in the test comment)
- [ ] `make vet && make test` green

## Notes

Budget figures from a developer machine are reported as such; the row closes on the CI runner.
