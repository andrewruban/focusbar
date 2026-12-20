---
id: T11
title: "Write the welcome user guide, the changelog entry and the roadmap status"
layer: "docs"
deps: ["T10"]
acs: ["AC-01", "AC-04", "AC-05"]
files_hint: ["docs/user-guide/first-launch.md", "CHANGELOG.md", "ROADMAP.md", "docs/architecture-map.md"]
owner: "Andrii R"
estimate: "S"
status: "done"
---

# T11 — Write the welcome user guide, the changelog entry and the roadmap status

## Why

Derives from Spec §7 (KPIs measured by hand), the manual e2e-through-UI rows of [test-plan.md](../test-plan.md). Spec: [spec.md](../spec.md); design: [sad.md](../sad.md); tests: [test-plan.md](../test-plan.md).

## What

Touches: `docs/user-guide/first-launch.md`, `CHANGELOG.md`, `ROADMAP.md`, `docs/architecture-map.md`.

## Definition of Done

- [ ] `docs/user-guide/first-launch.md` describes the welcome and the clean-account checks still to run; `CHANGELOG.md` [Unreleased] and `ROADMAP.md` Month 6 name the slice as not yet seen in the running app; the architecture map lists `App/FocusBar/Onboarding/`.
- [ ] `make vet && make test` green
