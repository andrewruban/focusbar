---
id: T3
title: "Add an observable segmentGeneration to SessionController"
layer: "app"
deps: ["T2"]
acs: ["AC-05"]
files_hint: ["App/FocusBar/Session/SessionController.swift", "App/FocusBarTests/SegmentGenerationTests.swift"]
owner: "Andrii R"
estimate: "S"
status: "done"
---

# T3 — Add an observable segmentGeneration to SessionController

## Why

Derives from ADR-0002; SAD §8 "Same segment". Shares SessionController with T2, so it follows it. Spec: [spec.md](../spec.md); design: [sad.md](../sad.md).

## What

Touches: `App/FocusBar/Session/SessionController.swift`, `App/FocusBarTests/SegmentGenerationTests.swift`.

## Definition of Done

- [ ] Tests show segmentGeneration increments once per new segment on the command, tick and reconcile paths, and not on pause, resume or a tick within a segment.
- [ ] `make vet && make test` green
