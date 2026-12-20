---
status: Accepted
owner: "Andrii R"
reviewers: []
updated_at: "2026-12-20"
feature_size: "M"
ticket: "release-packaging"
---

# 0003 — Notarize and staple the app, then the disk image, with notarytool

- **Status:** Accepted
- **Date:** 2026-12-20
- **Deciders:** the SAD's author, under the owner's standing instruction of 2026-12-17 to take the
  recommended option. Not individually reviewed by the owner (Andrii R).

## Context

An Engineer must be able to open FocusBar with no "could not be checked" warning, even with no
network connection (spec AC-01), and the disk image itself must be notarized (AC-02). Stapling
attaches Apple's ticket so that Gatekeeper need not look it up online. A ticket can be stapled to an
app bundle, a disk image or an installer package, but not to a zip file. The CI runner has no
Keychain profile; the Maintainer's Mac can have one.

## Decision drivers

- Spec AC-01 (offline), AC-02 (app and image notarized and stapled), AC-04 (a rejection names the
  step and includes Apple's reason), AC-05 (no credential printed).

## Considered options

The order is fixed by the spec: the app is notarized and stapled, then the image is built around it,
signed, notarized and stapled (AC-02). Notarizing only the image is excluded by AC-01 (offline first
open) and AC-02. The choice left is how `notarytool` authenticates.

1. **An App Store Connect team API key with the Developer role** (key file, key ID, issuer ID) in the
   `release` environment for CI, and a `notarytool` Keychain profile on the Maintainer's Mac. Zip the
   app with `ditto`, submit with `--wait`, staple.
2. **An Apple ID with an app-specific password**, in CI and locally. It works, but ties every release
   to the Maintainer's personal login. Revoking it means changing a credential the Maintainer also
   uses for other things. And an Apple ID with access to the team can do more than notarize.

## Decision outcome

**Chosen:** Option 1. The key gets the Developer role, the least that notarization needs, so a leaked
key cannot manage the account or its apps. The Keychain profile is the local alternative. On a status other than "Accepted", the step fetches the submission's log, prints
its issue summaries, and stops, naming the step (AC-04).

## Consequences

**Positive**
- The app and the image each work offline. After stapling, the release check confirms both tickets
  with `stapler validate`. It gets Gatekeeper's verdict on the app with `spctl --assess --type
  execute`, and on the image with `spctl --assess --type open --context
  context:primary-signature`, because the default execute assessment does not apply to a disk
  image.

**Negative**
- Two Apple waits per release; the spec's ≤ 45 min tag-to-draft target includes them, unmeasured
  until the first tag.
- `notarytool` output is parsed for the status, so a format change shows up as a stopped release.
  That is loud, not unsafe.

## Links

- Spec: [[../spec.md]] AC-01, AC-02, AC-04, AC-05
- SAD §6 (the tag-to-draft flow)
