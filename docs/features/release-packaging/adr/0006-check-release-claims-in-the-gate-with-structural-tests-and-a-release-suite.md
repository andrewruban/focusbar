---
status: Accepted
owner: "Andrii R"
reviewers: []
updated_at: "2026-12-20"
feature_size: "M"
ticket: "release-packaging"
---

# 0006 — Check release claims in the gate with structural tests and a release suite

- **Status:** Accepted
- **Date:** 2026-12-20
- **Deciders:** the SAD's author, under the owner's standing instruction of 2026-12-17 to take the
  recommended option. Not individually reviewed by the owner (Andrii R).

## Context

The spec turns FocusBar's claims into gate failures. AC-08 covers no network, analytics or logs.
AC-09 covers the listing's placeholders, traces and addresses; AC-12 the icon matching its master;
AC-13 the runbook naming only what exists and the install guide's parts; AC-05 the workflow's pins.
AC-07 needs the release check itself to be proven, and that means real builds with real
signatures, which the app-bundle test host cannot make. `KeyPrivacyTests` is the repository's
existing pattern for a structural source scan.

## Decision drivers

- Spec AC-05, AC-07, AC-08, AC-09, AC-12, AC-13; §6 "PR CI time added ≤ 5 min".
- CLAUDE.md: `make test` is the gate, packages *and* the app bundle; CI runs `make -k test`.

## Considered options

Checking only in the release workflow is excluded: AC-05, AC-08, AC-09, AC-12 and AC-13 each say the
gate fails. The choice left is where in the gate each check lives.

1. **Two layers in the gate.**
   - Swift tests in `App/FocusBarTests` for what is text: `ShippedCodePrivacyTests`,
     `ReleaseWorkflowTests`, `ReleaseDocumentsTests`, plus `AppIconTests` over the built app.
   - A shell release suite, `make test-release`, added to `make test`, for what needs tools: one
     ad-hoc Release build and its image, the release check on them and on deliberately broken
     re-signed copies, unit tests of the shell functions with stand-ins for `xcrun` and `gh`, and the
     icon `--check`.
2. **The release suite as its own CI step and make target, outside `make test`.** The local gate
   stays faster. But CLAUDE.md makes `make test` the gate, and a contributor who ran only the gate
   would never run the suite.
3. **All checks as Swift tests.** The test host cannot run `xcodebuild`, `codesign` on a fresh build
   or `hdiutil` reliably from inside a hosted test, so AC-07's negative cases would go unproven.

## Decision outcome

**Chosen:** Option 1. Text checks run where the existing scan pattern lives, and tool checks run as
a third suite of the same gate. CI picks both up with no workflow change because it already runs
`make -k test`.

## Consequences

**Positive**
- Every claim in the privacy policy, listing and runbook, and every pin in the workflow, is a named
  failure on the PR that breaks it.
- The release check is proven to fail on every break the spec names, not only to pass on a good
  build.

**Negative**
- `make test` grows by one Release build, one image and the suite (spec §6 caps the CI cost at
  5 min; measured at ship).
- A source scan can be fooled by code written to evade it. It guards against accident, not malice;
  review guards the rest.
- The suite needs a machine where `hdiutil` can mount images; the development Mac and the hosted
  runner both can.

## Links

- Spec: [[../spec.md]] AC-05, AC-07, AC-08, AC-09, AC-12, AC-13
- `KeyPrivacyTests` (`global-hotkeys`), `Makefile` target `test`
