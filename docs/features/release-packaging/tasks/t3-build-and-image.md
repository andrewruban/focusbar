---
id: T3
title: "Add build-app.sh and make-dmg.sh for test and release modes"
layer: "app"
deps: ["T2"]
acs: ["AC-01", "AC-07", "AC-10", "AC-14"]
files_hint: ["scripts/release/build-app.sh", "scripts/release/make-dmg.sh", "scripts/release/dmg-read-me.txt", "scripts/release/tests/build_tests.sh"]
owner: "Andrii R"
estimate: "M"
status: "todo"
---

# T3 — Add build-app.sh and make-dmg.sh for test and release modes

## Why

Derives from SAD §4 (disk image, decided inline), §5 (`build-app.sh`, `make-dmg.sh`); ADR-0002. Spec: [spec.md](../spec.md) AC-01, AC-07, AC-10, AC-14; design: [sad.md](../sad.md); tests: [test-plan.md](../test-plan.md).

## What

Touches: `scripts/release/build-app.sh`, `scripts/release/make-dmg.sh`, `scripts/release/dmg-read-me.txt`, `scripts/release/tests/build_tests.sh`.

## Definition of Done

- [ ] The release suite builds one test build: its signed entitlements are exactly the declared ones (no `get-task-allow`), `CFBundleVersion` is the commit count, the signature is ad hoc with the hardened runtime; the image mounts read-only and holds exactly FocusBar.app, an `Applications` link to `/Applications` and the read-me whose name asks to drag FocusBar to Applications and whose text says open at login needs Applications; release mode refuses to start without an identity.
- [ ] `make vet && make test` green
