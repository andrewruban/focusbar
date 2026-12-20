---
id: T13
title: "Write the shortcuts user guide and correct the architecture map"
layer: "docs"
deps: ["T12"]
acs: ["AC-06", "AC-08"]
files_hint: ["docs/user-guide/global-shortcuts.md", "docs/architecture-map.md", "README.md"]
owner: "Andrii R"
estimate: "S"
status: "done"
---

# T13 — Write the shortcuts user guide and correct the architecture map

## Why

Derives from SAD §2 (the plan wording kept for its constraint only); spec AC-08. Spec: [spec.md](../spec.md); design: [sad.md](../sad.md).

## What

Touches: `docs/user-guide/global-shortcuts.md`, `docs/architecture-map.md`, `README.md`.

## Definition of Done

- [ ] docs/user-guide/global-shortcuts.md describes both shortcuts, the second press, refusals, protected typing and the switch; architecture-map.md no longer says the hotkeys use event monitors; README links the guide.
- [ ] `make vet && make test` green
