---
id: T1
title: "Add holdsAnyRecord to the reset port, LocalDataStore and the coordinator"
layer: "infra"
deps: []
acs: ["AC-06", "AC-13"]
files_hint: ["Packages/FocusData/Sources/FocusData/LocalDataResetting.swift", "Packages/FocusData/Sources/FocusData/LocalDataStore.swift", "Packages/FocusData/Tests/FocusDataTests/LocalDataStoreTests.swift", "App/FocusBar/Session/SessionPersistenceCoordinator.swift", "App/FocusBarTests/Support/LocalDataResetTestDoubles.swift", "App/FocusBarTests/FirstLaunchRecordReadTests.swift"]
owner: "Andrii R"
estimate: "S"
status: "done"
---

# T1 — Add holdsAnyRecord to the reset port, LocalDataStore and the coordinator

## Why

Derives from SAD §5 (`LocalDataResetting.holdsAnyRecord()`, `SessionPersistenceCoordinator.holdsAnyRecord()`), §8 (concurrency); ADR-0001. Spec: [spec.md](../spec.md); design: [sad.md](../sad.md); tests: [test-plan.md](../test-plan.md).

## What

Touches: `Packages/FocusData/Sources/FocusData/LocalDataResetting.swift`, `Packages/FocusData/Sources/FocusData/LocalDataStore.swift`, `Packages/FocusData/Tests/FocusDataTests/LocalDataStoreTests.swift`, `App/FocusBar/Session/SessionPersistenceCoordinator.swift`, `App/FocusBarTests/Support/LocalDataResetTestDoubles.swift`, `App/FocusBarTests/FirstLaunchRecordReadTests.swift`.

Compile-coupled: the port gains a method, so the FocusData change and the app's two test doubles land in one commit.

## Definition of Done

- [ ] FocusData tests show the store reports no record when empty or holding only the live snapshot and a record for each other kind of the current schema; app tests show the coordinator's read throws when the store is not durable or has no reset port; every LocalDataResetting conformer compiles with the new method.
- [ ] `make vet && make test` green
