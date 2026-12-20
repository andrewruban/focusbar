---
id: T7
title: "Add draft-release.sh and ci-keychain.sh"
layer: "app"
deps: ["T2"]
acs: ["AC-02", "AC-05"]
files_hint: ["scripts/release/draft-release.sh", "scripts/release/ci-keychain.sh", "scripts/release/tests/draft_tests.sh", "scripts/release/tests/stubs"]
owner: "Andrii R"
estimate: "M"
status: "done"
---

# T7 — Add draft-release.sh and ci-keychain.sh

## Why

Derives from SAD §5 (`draft-release.sh`, `ci-keychain.sh`), §6 (re-run branch), §8 (credentials). Spec: [spec.md](../spec.md) AC-02, AC-05; design: [sad.md](../sad.md); tests: [test-plan.md](../test-plan.md).

## What

Touches: `scripts/release/draft-release.sh`, `scripts/release/ci-keychain.sh`, `scripts/release/tests/draft_tests.sh`, `scripts/release/tests/stubs`.

## Definition of Done

- [x] Release-suite cases with a stand-in `gh`: no release → draft created with the image, checksum and toolchain; an earlier draft → deleted then created; a published release → stops naming it, nothing changed. With a stand-in `security`: setup creates, unlocks and imports into a temporary keychain and adds it to the search list; teardown deletes it and restores the list; neither prints a secret.
- [x] `make vet && make test` green
