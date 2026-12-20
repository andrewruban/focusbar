---
id: T2
title: "Add lib.sh (version, tag check, build number, named steps) and the release suite runner"
layer: "app"
deps: []
acs: ["AC-03", "AC-04", "AC-14"]
files_hint: ["scripts/release/lib.sh", "scripts/release/tests/run.sh", "scripts/release/tests/lib_tests.sh", "Makefile"]
owner: "Andrii R"
estimate: "M"
status: "todo"
---

# T2 — Add lib.sh (version, tag check, build number, named steps) and the release suite runner

## Why

Derives from SAD §5 (`lib.sh`, `scripts/release/tests/run.sh`), §8 (failure handling, determinism); ADR-0004, ADR-0006. Spec: [spec.md](../spec.md) AC-03, AC-04, AC-14; design: [sad.md](../sad.md); tests: [test-plan.md](../test-plan.md).

## What

Touches: `scripts/release/lib.sh`, `scripts/release/tests/run.sh`, `scripts/release/tests/lib_tests.sh`, `Makefile`.

## Definition of Done

- [ ] Release-suite cases show: a version tag of three whole numbers is accepted and `v1.0`, `v1.0.0-rc1`, `1.0.0` are refused; a mismatch stops naming both numbers and that the release PR must raise the version; a non-three-number `MARKETING_VERSION` is refused; the build number equals `git rev-list --count HEAD` and a shallow clone is refused; a failing named step prints `stopped at: <step>` and exits non-zero; `make test-release` runs the suite and `make test` includes it.
- [ ] `make vet && make test` green
