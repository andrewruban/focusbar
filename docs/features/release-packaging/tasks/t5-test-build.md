---
id: T5
title: "Add test-build.sh and make test-build"
layer: "app"
deps: ["T4"]
acs: ["AC-06"]
files_hint: ["scripts/release/test-build.sh", "scripts/release/tests/run.sh", "Makefile"]
owner: "Andrii R"
estimate: "S"
status: "done"
---

# T5 — Add test-build.sh and make test-build

## Why

Derives from SAD §5 (`test-build.sh`), §6 (a test build on the Maintainer's Mac). Spec: [spec.md](../spec.md) AC-06; design: [sad.md](../sad.md); tests: [test-plan.md](../test-plan.md).

## What

Touches: `scripts/release/test-build.sh`, `scripts/release/tests/run.sh`, `Makefile`.

## Definition of Done

- [ ] `make test-build` makes an image whose name says test build and not for distribution, runs the release check in test mode on it, prints each check, the total time and the closing message that a signed release needs the Maintainer's credentials; the release suite builds through it once and reuses the output for the broken-copy cases.
- [ ] `make vet && make test` green
