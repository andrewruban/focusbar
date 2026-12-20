---
id: T8
title: "Add setup-toolchain.sh, the release workflow and ReleaseWorkflowTests"
layer: "wiring"
deps: ["T6", "T7"]
acs: ["AC-02", "AC-03", "AC-05"]
files_hint: ["scripts/release/setup-toolchain.sh", ".github/workflows/release.yml", "App/FocusBarTests/ReleaseWorkflowTests.swift"]
owner: "Andrii R"
estimate: "M"
status: "todo"
---

# T8 — Add setup-toolchain.sh, the release workflow and ReleaseWorkflowTests

## Why

Derives from SAD §4 (5), §5 (`setup-toolchain.sh`, `release.yml`, `ReleaseWorkflowTests`), §7; ADR-0005. Spec: [spec.md](../spec.md) AC-02, AC-03, AC-05; design: [sad.md](../sad.md); tests: [test-plan.md](../test-plan.md).

## What

Touches: `scripts/release/setup-toolchain.sh`, `.github/workflows/release.yml`, `App/FocusBarTests/ReleaseWorkflowTests.swift`.

## Definition of Done

- [ ] `ReleaseWorkflowTests` pass on `release.yml` and fail on each mutation: an added branch, pull-request or dispatch trigger; a `uses:` without a 40-hex commit; a job that builds without `setup-toolchain.sh`; the release job without the `release` environment; a secret in a `run:` line; `set -x`; a missing main-line check; checkout without full history. `setup-toolchain.sh` names Xcode 26.6 by path and XcodeGen 2.49.1 with its SHA-256 sum.
- [ ] `make vet && make test` green
