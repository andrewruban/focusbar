---
id: T11
title: "Add the App Store listing draft, the support page, and the listing checks"
layer: "docs"
deps: ["T9", "T10"]
acs: ["AC-09"]
files_hint: ["docs/app-store/listing.md", "SUPPORT.md", "README.md", ".github/workflows/ci.yml", "App/FocusBarTests/ReleaseDocumentsTests.swift"]
owner: "Andrii R"
estimate: "M"
status: "done"
---

# T11 — Add the App Store listing draft, the support page, and the listing checks

## Why

Derives from SAD §5 (listing draft, `SUPPORT.md`, `ReleaseDocumentsTests`); ADR-0007. Spec: [spec.md](../spec.md) AC-09; design: [sad.md](../sad.md); tests: [test-plan.md](../test-plan.md).

## What

Touches: `docs/app-store/listing.md`, `SUPPORT.md`, `README.md`, `.github/workflows/ci.yml`, `App/FocusBarTests/ReleaseDocumentsTests.swift`.

## Definition of Done

- [x] `ReleaseDocumentsTests` show the listing has every field AC-09 names, each feature traced to an existing spec in a folder with a part report, every address a main-line file address of an existing file, and no placeholder token, failing on each planted break; `SUPPORT.md` sends Engineers to the public repository's issues with no personal e-mail address; README links the install guide; `ci.yml`'s header comment is corrected.
- [x] `make vet && make test` green
