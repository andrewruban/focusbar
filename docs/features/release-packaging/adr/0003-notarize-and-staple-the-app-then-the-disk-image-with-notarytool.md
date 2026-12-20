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

1. **`notarytool` twice, app then image.** Zip the signed app with `ditto`, submit with `--wait`,
   staple the app. Build the image around the stapled app, sign it, submit it, staple it. Use an App
   Store Connect API key (key file, key ID, issuer ID) in CI and a Keychain profile locally.
2. **Notarize only the image.** Apple's service also records the nested app's code, so an online
   first launch works. But the copied app carries no stapled ticket, and an offline first launch
   from Applications may be refused, which fails AC-01's "no network connection".
3. **Authenticate with an Apple ID and an app-specific password** instead of an API key. It works,
   but ties the release to a personal login, and the key can be revoked on its own without touching
   the Maintainer's Apple ID.

## Decision outcome

**Chosen:** Option 1, with the API key in the `release` environment and the Keychain profile as the
local alternative. On a status other than "Accepted", the step fetches the submission's log, prints
its issue summaries, and stops, naming the step (AC-04).

## Consequences

**Positive**
- The app and the image each work offline, and the release check confirms both tickets
  (`stapler validate`) and Gatekeeper's verdict (`spctl --assess`) after stapling.

**Negative**
- Two Apple waits per release; the spec's ≤ 45 min tag-to-draft target includes them, unmeasured
  until the first tag.
- `notarytool` output is parsed for the status, so a format change shows up as a stopped release.
  That is loud, not unsafe.

## Links

- Spec: [[../spec.md]] AC-01, AC-02, AC-04, AC-05
- SAD §6 (the tag-to-draft flow)
