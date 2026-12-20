---
id: T4
title: "Add check-release.sh and its broken-copy cases"
layer: "app"
deps: ["T1", "T3"]
acs: ["AC-01", "AC-07", "AC-11", "AC-12"]
files_hint: ["scripts/release/check-release.sh", "scripts/release/tests/check_tests.sh"]
owner: "Andrii R"
estimate: "L"
status: "done"
---

# T4 — Add check-release.sh and its broken-copy cases

## Why

Derives from SAD §5 (`check-release.sh`), §8 (one check, two modes), §10 (nothing unchecked ships); ADR-0006. Spec: [spec.md](../spec.md) AC-01, AC-07, AC-11, AC-12; design: [sad.md](../sad.md); tests: [test-plan.md](../test-plan.md).

## What

Touches: `scripts/release/check-release.sh`, `scripts/release/tests/check_tests.sh`.

## Definition of Done

- [ ] The release check passes the good test build and fails, naming the check, on each re-signed broken copy: unsigned, extra entitlement, `get-task-allow`, no sandbox, other bundle identifier, no icon renditions, wrong version, wrong build number, ad hoc checked as a release, image without the Applications link, image over the size limit; it prints one line per check, the image size and its own timing.
- [ ] `make vet && make test` green
