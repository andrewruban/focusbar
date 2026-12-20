---
id: T10
title: "Rewrite the runbook, add the install guide and ReleaseDocumentsTests for both"
layer: "docs"
deps: ["T5", "T6", "T7", "T8"]
acs: ["AC-10", "AC-11", "AC-13"]
files_hint: ["docs/deployment/README.md", "docs/user-guide/install.md", "App/FocusBarTests/ReleaseDocumentsTests.swift"]
owner: "Andrii R"
estimate: "M"
status: "done"
---

# T10 — Rewrite the runbook, add the install guide and ReleaseDocumentsTests for both

## Why

Derives from SAD §5 (runbook, install guide, `ReleaseDocumentsTests`); spec §1 (no appcast). Spec: [spec.md](../spec.md) AC-10, AC-11, AC-13; design: [sad.md](../sad.md); tests: [test-plan.md](../test-plan.md).

## What

Touches: `docs/deployment/README.md`, `docs/user-guide/install.md`, `App/FocusBarTests/ReleaseDocumentsTests.swift`.

## Definition of Done

- [x] `ReleaseDocumentsTests` show every code-formatted repository path and make command in the runbook exists, and fail naming a planted missing one; the install guide has the four fixed headings (installing from the disk image, the first open, open at login needs Applications, macOS asks about existing data) and the test fails naming a missing heading; the runbook carries the Maintainer's one-time setup (environment, reviewer, tag pattern, tag rule, secrets, Developer-role key), the test build, the tag release, the App Store steps, rollback, evidence; no appcast.
- [x] `make vet && make test` green
