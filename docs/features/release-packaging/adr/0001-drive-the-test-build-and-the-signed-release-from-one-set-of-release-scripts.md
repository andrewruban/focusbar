---
status: Accepted
owner: "Andrii R"
reviewers: []
updated_at: "2026-12-20"
feature_size: "M"
ticket: "release-packaging"
---

# 0001 — Drive the test build and the signed release from one set of release scripts

- **Status:** Accepted
- **Date:** 2026-12-20
- **Deciders:** the SAD's author, under the owner's standing instruction of 2026-12-17 to take the
  recommended option. Not individually reviewed by the owner (Andrii R).

## Context

The Maintainer must be able to make and check a test build with no credentials (spec AC-06), and a
version tag must build, sign, notarize and check a signed release (AC-02). Both pass the same release
check (AC-07). The author has no Developer ID, so the only release logic that can be exercised
before the Maintainer's first tag is logic that also runs without one. The old runbook kept the steps
as commands to type by hand, and named a script that never existed.

## Decision drivers

- Spec AC-02, AC-06, AC-07, AC-13.
- §1 quality goal 3: one path, checkable without the account.
- No third-party dependencies (CLAUDE.md).

## Considered options

1. **Release scripts under `scripts/release/`, with a test mode and a release mode, called by a
   `make test-build` target, by the release suite in the gate, and by a thin release workflow.**
2. **The release steps written inline in the workflow file**, plus a separate local script for the
   test build. The two paths would share no code, so the gate could not exercise what the tag runs,
   and the workflow could only be run by pushing a tag.
3. **Xcode's archive and export path driven from the workflow**, with the test build done in Xcode by
   hand. This needs a checked-in export options file per mode, and still leaves the image and the
   check to scripts.

## Decision outcome

**Chosen:** Option 1. Every step the tag runs, apart from the keychain import and the draft upload,
is a script the gate runs in test mode on every pull request. The workflow adds only what needs the
runner: the temporary keychain, the environment's secrets and the draft. The Maintainer can run
`release.sh` on their own Mac with their Keychain if the workflow is unavailable.

## Consequences

**Positive**
- A broken build, image or check step turns the gate red on the PR that broke it, not on release day.
- The runbook names a handful of scripts and make targets that the gate proves exist (AC-13).

**Negative**
- Shell scripts that must stay compatible with bash 3.2, plus a hand-rolled shell test runner (no
  third-party test framework).
- The signed-only branches (Developer ID, notarization, stapling) are exercised only with stand-ins
  until the first tag.

## Links

- Spec: [[../spec.md]] AC-02, AC-06, AC-07, AC-13
- SAD §4 (1), §5
