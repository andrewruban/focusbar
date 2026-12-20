---
status: Accepted
owner: "Andrii R"
reviewers: []
updated_at: "2026-12-20"
feature_size: "M"
ticket: "release-packaging"
---

# 0004 — Take the version from the source and the build number from the commit count

- **Status:** Accepted
- **Date:** 2026-12-20
- **Deciders:** the SAD's author, under the owner's standing instruction of 2026-12-17 to take the
  recommended option. Not individually reviewed by the owner (Andrii R).

## Context

The tag and the app must agree on the version (spec AC-03). The build number must rise from one
signed release to the next without the Maintainer setting it, and be the same for every build of a
commit (AC-14). The App Store refuses a build number it has seen, and the number can never go back
down once a build is uploaded, so the scheme is hard to change after the first release.
`project.yml` holds `MARKETING_VERSION: "0.6.0"` and `CURRENT_PROJECT_VERSION: "1"`, and
`Info.plist` reads both.

## Decision drivers

- Spec AC-03, AC-07 (version and build number in the check), AC-14.
- Irreversibility of build numbers on App Store Connect.

## Considered options

1. **Version from `MARKETING_VERSION`, compared to the tag character for character. Build number =
   `git rev-list --count HEAD` of the built commit**, passed as `CURRENT_PROJECT_VERSION` at build
   time. Test builds use the same rule.
2. **A date-and-time build number** (for example `202612201530`). It rises over time, but two builds
   of one commit get different numbers, which fails AC-14's "same for every build of the same
   commit".
3. **The workflow's run number.** It rises, but re-running a tag changes it, it differs from any
   local build of the same commit, and it starts over if the workflow file is renamed.
4. **The version taken from the tag and written into the build**, with no check against the source.
   The source would then not say what it ships, and a tag on the wrong commit would build a wrong app
   with the right number.

## Decision outcome

**Chosen:** Option 1. A later commit on the main line has every earlier commit in its history, plus
itself, so its count is strictly larger. The workflow checks out full history (`fetch-depth: 0`) so
the count is complete, and `ReleaseWorkflowTests` asserts that. `CURRENT_PROJECT_VERSION` in
`project.yml` stays as the value for builds that go through no release script (the gate, `make run`).

## Consequences

**Positive**
- The Maintainer sets nothing but the version, and only in the release PR.
- The release check knows the build number it expects, from the same function.

**Negative**
- A rewrite of `main`'s history that drops commits could lower the count. The rewrite of 2026-12-20
  happened before any release; a later one would need a build-number floor added here.
- A shallow clone gives a wrong count; the workflow test guards CI, and the script refuses to run
  in a shallow clone.

## Links

- Spec: [[../spec.md]] AC-03, AC-07, AC-14; CONTEXT "Build number"
- `project.yml` `MARKETING_VERSION`, `CURRENT_PROJECT_VERSION`
