---
id: T6
title: "Add KeyLabelProviding and the Latin-layout adapter"
layer: "ports"
deps: ["T1"]
acs: ["AC-15"]
files_hint: ["App/FocusBar/Shortcuts/KeyLabelProviding.swift", "App/FocusBarTests/KeyLabelTests.swift"]
owner: "Andrii R"
estimate: "S"
status: "done"
---

# T6 — Add KeyLabelProviding and the Latin-layout adapter

## Why

Derives from SAD §8 "Physical keys and labels"; spec AC-15. Spec: [spec.md](../spec.md); design: [sad.md](../sad.md).

## What

Touches: `App/FocusBar/Shortcuts/KeyLabelProviding.swift`, `App/FocusBarTests/KeyLabelTests.swift`.

## Definition of Done

- [ ] Tests with a fixed provider show labels follow the provider and fall back to the US letter; the adapter builds and re-reads on an input-source change notification.
- [ ] `make vet && make test` green
