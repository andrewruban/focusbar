---
id: T9
title: "Add ShippedCodePrivacyTests and the privacy policy"
layer: "tests"
deps: []
acs: ["AC-08"]
files_hint: ["App/FocusBarTests/ShippedCodePrivacyTests.swift", "PRIVACY.md"]
owner: "Andrii R"
estimate: "S"
status: "todo"
---

# T9 — Add ShippedCodePrivacyTests and the privacy policy

## Why

Derives from SAD §5 (`ShippedCodePrivacyTests`, `PRIVACY.md`), §8 (privacy); ADR-0006, ADR-0007. Spec: [spec.md](../spec.md) AC-08; design: [sad.md](../sad.md); tests: [test-plan.md](../test-plan.md).

## What

Touches: `App/FocusBarTests/ShippedCodePrivacyTests.swift`, `PRIVACY.md`.

## Definition of Done

- [ ] `ShippedCodePrivacyTests` pass on `App/FocusBar` and `Packages/*/Sources` and fail, naming the file, the call and the claim, for a planted networking call, logging call or package dependency from outside the repository; `PRIVACY.md` states no data collected, everything kept on the Mac, no network connection, and names the gate checks that back each claim.
- [ ] `make vet && make test` green
