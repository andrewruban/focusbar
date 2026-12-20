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

The rules are fixed by the spec. The version is the source's and must equal the tag (AC-03). The
build number is the count of commits in the built commit's history (AC-14). Date-based numbers,
run numbers and a version taken from the tag are therefore excluded, not weighed. The choice left
is where and how the scripts compute both and hand them to the build.

1. **Computed by `lib.sh` from the checkout at build time.** The version is read from `project.yml`'s
   single `MARKETING_VERSION` line. The build number is `git rev-list --count HEAD`, and `lib.sh`
   refuses to run in a shallow clone. The number is passed to `xcodebuild` as
   `CURRENT_PROJECT_VERSION` and given to the release check as the expected value. Test builds and
   the tag use the same function.
2. **Computed by the workflow and passed to the scripts as inputs.** The scripts would trust their
   input. A local test build would need its own computation, so two implementations could drift.
3. **Written into the project files at build time** (`agvtool` or a `sed` over `project.yml`). That
   leaves the working tree changed after every build, and a release built from a dirty tree no
   longer matches its commit.

## Decision outcome

**Chosen:** Option 1. A later commit on the main line has every earlier commit in its history, plus
itself, so its count is strictly larger. Option 1 is also the only one where the build and its check
cannot disagree. The workflow checks out full history (`fetch-depth: 0`) so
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
