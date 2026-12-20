---
status: Accepted
owner: "Andrii R"
reviewers: []
updated_at: "2026-12-20"
feature_size: "M"
ticket: "release-packaging"
---

# 0002 — Sign at build time with build-setting overrides, keeping the project unsigned

- **Status:** Accepted
- **Date:** 2026-12-20
- **Deciders:** the SAD's author, under the owner's standing instruction of 2026-12-17 to take the
  recommended option. Not individually reviewed by the owner (Andrii R).

## Context

`project.yml` sets `CODE_SIGNING_ALLOWED: "NO"` for every build. The gate's test host depends on
that, and `make run` already overrides it to sign ad hoc. A signed release needs the Developer ID,
the hardened runtime and a secure timestamp. It must not carry `com.apple.security.get-task-allow`,
which Xcode injects into every signed build unless told not to; the probe of 2026-12-20 found it in
an ad-hoc Release build. Both modes need the build number stamped in (ADR-0004).

## Decision drivers

- Spec AC-02, AC-07 (exact entitlements, hardened runtime, timestamp), AC-14.
- The gate stays as it is (`make vet && make test`, unsigned test host).

## Considered options

1. **`xcodebuild build -configuration Release` with signing settings passed on the command line**:
   `CODE_SIGNING_ALLOWED=YES`, `CODE_SIGNING_REQUIRED=YES`, `CODE_SIGN_IDENTITY` ("Developer ID
   Application" or `-`),
   `CODE_SIGN_STYLE=Manual`, `DEVELOPMENT_TEAM`, `ENABLE_HARDENED_RUNTIME=YES`,
   `CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO`, `OTHER_CODE_SIGN_FLAGS=--timestamp` (release mode), and
   `CURRENT_PROJECT_VERSION=<build number>`.
2. **`xcodebuild archive` then `-exportArchive` with an export options file** for Developer ID. This
   is Apple's documented path. It needs a checked-in options file per mode and signs twice (the
   archive, then the re-sign on export), and the test mode would still need option 1's overrides.
3. **Turn signing on in `project.yml`** for the Release configuration only. The project would then
   need a team and an identity every machine has, the gate could not build Release without one, and
   a contributor without the account could not build at all.
4. **Build unsigned, then sign with `codesign` by hand.** That means re-implementing Xcode's nested
   signing order and the entitlements handling.

## Decision outcome

**Chosen:** Option 1. One build command, two sets of overrides, no checked-in signing
configuration. The first three overrides are the ones `make run` already uses for ad-hoc signing
(`CODE_SIGNING_ALLOWED`, `CODE_SIGNING_REQUIRED`, `CODE_SIGN_IDENTITY`). The rest are added here.
A probe on 2026-12-20 showed the effect of `CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO`: an ad-hoc
Release build's signed entitlements were exactly `com.apple.security.app-sandbox`. The probe also
showed that `CURRENT_PROJECT_VERSION=777` reached `CFBundleVersion`.

## Consequences

**Positive**
- The gate, `make run` and the test host keep working with signing off.
- `get-task-allow` never appears, and the release check proves it (exact entitlements, AC-07).

**Negative**
- Setting names are Xcode build settings. A future Xcode that renames one would break the build
  loudly, in the release suite, not silently.
- An App Store build (Apple Distribution plus a provisioning profile) is not covered. The runbook
  does it through Xcode's Organizer, by hand, since the App Store is prepared, not submitted.

## Links

- Spec: [[../spec.md]] AC-02, AC-07, AC-14
- `Makefile` target `run` (the ad-hoc precedent)
