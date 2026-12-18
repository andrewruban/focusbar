---
id: T3
title: "Add the WorklogPreferenceStoring port and its WorklogStore implementation"
layer: "infra"
deps: ["T2"]
acs: ["AC-14", "AC-16"]
files_hint: ["Packages/FocusData/Sources/FocusData/WorklogPreferenceStoring.swift", "Packages/FocusData/Sources/FocusData/WorklogStore.swift", "Packages/FocusData/Tests/FocusDataTests/WorklogStorePreferenceTests.swift", "Packages/FocusData/Tests/FocusDataTests/WorklogPreferenceWriteLatencyBenchmarkTests.swift"]
owner: "Andrii R"
estimate: "S"
status: "done"
---

# T3 — Add the WorklogPreferenceStoring port and its WorklogStore implementation

## Why

[adr/0004](../adr/0004-store-the-overtime-preference-as-a-schemav4-row.md); [spec AC-14, AC-16](../spec.md).

## What

The two-method port and its upsert onto the fixed id in `WorklogStore`. A write-latency benchmark in the existing convention.

## Definition of Done

- [ ] Missing row reads `true`
- [ ] Save then reopen on disk returns the saved value
- [ ] Ten saves leave one row
- [ ] Benchmark asserts the 50 ms p95 budget of spec §6
- [ ] `make vet && make test` green

## Notes

No default implementations on the port. Does not touch `SessionEnrichmentStoring`.
