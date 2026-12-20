# Deployment — FocusBar (macOS)

FocusBar is a sandboxed macOS menu-bar app with no server. A release is a disk image signed with the
Maintainer's Developer ID, notarized and stapled by Apple, attached to a draft release on the public
repository's releases page, and published by the Maintainer. Engineers download it and install it by
hand (`docs/user-guide/install.md`). FocusBar never updates itself and makes no network connection
(`PRIVACY.md`), so nothing reaches an installed copy until its Engineer installs a newer image.

Everything below names only what exists in this repository; `ReleaseDocumentsTests` checks every
code-formatted path and `make` command on this page on every gate run. Design:
`docs/features/release-packaging/sad.md`; decisions: `docs/features/release-packaging/adr/`.

| What | Where |
|---|---|
| A checked test build, no account needed | `make test-build` → `scripts/release/test-build.sh` |
| The signed release, one command | `scripts/release/release.sh` |
| Its parts | `scripts/release/build-app.sh`, `scripts/release/make-dmg.sh`, `scripts/release/check-release.sh`, `scripts/release/lib.sh` |
| The draft release | `scripts/release/draft-release.sh` |
| CI credentials and toolchain | `scripts/release/ci-keychain.sh`, `scripts/release/setup-toolchain.sh` |
| The release workflow | `.github/workflows/release.yml` |
| The icon | `scripts/release/make-app-icon.swift`, `make app-icon` |
| The release suite (part of `make test`) | `scripts/release/tests/run.sh`, `make test-release` |

## One-time setup

Done once by the Maintainer. None of it can be checked from the source, so it is unchecked until
done; the first tag release is what proves it.

**Apple Developer Program.**

1. A **Developer ID Application** certificate. Export it with its private key from Keychain Access
   as a `.p12` with a password. Keep it in the login keychain too, for releases from this Mac.
2. An **App Store Connect API key** with the **Developer** role (Users and Access › Integrations ›
   Team Keys). Download the `.p8` once; note its key ID and the issuer ID. The Developer role can
   notarize and nothing more.
3. For releases from this Mac, store the key as a `notarytool` keychain profile:
   `xcrun notarytool store-credentials focusbar-notary --key AuthKey_<id>.p8 --key-id <id> --issuer <issuer>`.

**The `release` environment** (repository Settings › Environments › New environment, named
`release`):

- **Required reviewers:** the Maintainer. The release job waits for this approval.
- **Deployment branches and tags:** selected tags only, with the tag rule `v*.*.*`. The workflow's own
  trigger, `v[0-9]+.[0-9]+.[0-9]+`, is the exact one; the environment rule's glob syntax cannot
  express "digits only".
- **Environment secrets:**

  | Secret | Value |
  |---|---|
  | `DEVELOPER_ID_P12_BASE64` | the `.p12`, base64-encoded: `base64 -i DeveloperID.p12 \| pbcopy` |
  | `DEVELOPER_ID_P12_PASSWORD` | the `.p12`'s password |
  | `KEYCHAIN_PASSWORD` | any long random value; it protects the job's temporary keychain |
  | `NOTARY_API_KEY_P8_BASE64` | the `.p8`, base64-encoded |
  | `NOTARY_API_KEY_ID` | the key ID |
  | `NOTARY_API_ISSUER_ID` | the issuer ID |

- **Environment variables:** `RELEASE_SIGNING_IDENTITY` — the certificate's full name as
  `security find-identity -v -p codesigning` prints it, `Developer ID Application: <name> (<team>)`
  — and `RELEASE_TEAM_ID`, the team ID in brackets.

Never put these in plain repository secrets: a workflow changed on any branch can read those.

**The version-tag rule** (repository Settings › Rules › Rulesets › New tag ruleset): target tags
matching `v*`; restrict creations, updates and deletions; bypass list: the Maintainer only. Nobody
else can then push, move or delete a version tag.

## A test build

```bash
make test-build
```

No account, no credentials. It builds FocusBar signed ad hoc, puts it in an image named
`FocusBar-<version>-build<N>-TEST-BUILD-not-for-distribution.dmg`, and runs the release check in test
mode on the app and the image; it prints each check, the image's path and the time it took. It does
not run the gate (`make vet && make test` does). The image is for checking the packaging on this Mac:
another Mac will not open it without an override, and it is never attached to a release.

## A release from a version tag

1. **The release pull request.** Raise `MARKETING_VERSION` in `project.yml` to the new version (three
   whole numbers), move `CHANGELOG.md`'s Unreleased entries under it, and merge the pull request to
   `main` once the gate is green. The build number needs no edit: it is the commit count of the
   tagged commit.
2. **The tag.** On the merge commit:
   ```bash
   git fetch origin main
   git tag v1.0.0 origin/main
   git push origin v1.0.0
   ```
3. **The gate job** starts on its own: the tagged commit must be on `main`, the tag must equal
   `MARKETING_VERSION`, then the pinned toolchain and `make vet && make test`. A mismatch stops here,
   before anything is built, naming both numbers.
4. **Approve** the `release` job when GitHub asks (the run's page, Review deployments). It builds and
   signs, runs the release check, notarizes and staples the app, makes and signs the image, notarizes
   and staples the image, runs the release check again on the stapled pair, and makes a draft
   release with `FocusBar-<version>.dmg`, its `.sha256` and `toolchain.txt`.
5. **Read the draft.** Download the image, then on this Mac:
   ```bash
   shasum -a 256 -c FocusBar-1.0.0.dmg.sha256
   xcrun stapler validate FocusBar-1.0.0.dmg
   spctl --assess --type open --context context:primary-signature -vv FocusBar-1.0.0.dmg
   ```
   Open the image, drag FocusBar to Applications on a clean macOS user account, and walk
   `docs/user-guide/install.md`.
6. **Publish** the draft. Only the Maintainer does; nothing publishes on its own.

**When a run stops.** Every stop prints `✖ stopped at: <step> — <reason>`, naming the step and, for a
missing credential, the variable (never its value). A rejection by Apple prints Apple's status and
the issues from the notarization log. Nothing is uploaded unless every check passed. Fix the cause
and re-run the failed jobs from the run's page: a re-run replaces the draft an earlier attempt made.
If the release for that tag is already published, the run stops and changes nothing; a published
version is never replaced — release the next version instead.

**From this Mac instead of the workflow** (when GitHub is unavailable), on a clean checkout of the
tag with the Developer ID in the login keychain:

```bash
export RELEASE_SIGNING_IDENTITY="Developer ID Application: <name> (<team>)" RELEASE_TEAM_ID=<team>
export NOTARY_KEYCHAIN_PROFILE=focusbar-notary
scripts/release/release.sh v1.0.0
```

It runs the same steps and leaves the image, checksum and `toolchain.txt` in
`.build/release-out/v1.0.0/`; `scripts/release/draft-release.sh` makes the draft from that folder
with the GitHub CLI.

**Before the first tag.** On the hosted runner, two reset-latency benchmarks of the app-chrome
settings feature fail their 2-second budget most runs, and the gate job runs the whole gate, so a tag
release currently stops at the gate. Raising the budget, or running those benchmarks elsewhere, is
the Maintainer's decision (`docs/features/release-packaging/spec.md` §8).

## The Mac App Store

The App Store build is made and uploaded from Xcode, not by the release scripts:

1. In App Store Connect, create the app record with the bundle ID `com.focusbar.app`.
2. Fill the listing — name, subtitle, description, keywords, the Productivity category, the privacy
   answer "Data Not Collected", the age rating, and the privacy policy and support addresses — from
   `docs/app-store/listing.md`, which the gate checks for placeholders, untraced features and
   addresses with no file.
3. In Xcode: Product › Archive with an **Apple Distribution** certificate and App Store signing, then
   Organizer › Distribute App › App Store Connect › Upload.
4. Take the screenshots the listing names, on a clean account, and submit for review.

Whether v1.0.0 goes to the App Store at all, and under which name, are open questions for the
Maintainer (`docs/features/release-packaging/spec.md` §8).

## Rollback

There is nothing to roll back on Engineers' Macs: nothing updates itself.

- **A published release with a defect:** edit its release notes to say not to install it and which
  version to use, and release a fixed next version. Do not move or delete its tag; the tag rule
  forbids it, and its image and checksum stay as the record of what shipped. Earlier releases stay
  on the releases page, so an Engineer can reinstall the previous image.
- **A draft that should not be published:** delete the draft; the tag stays, and a re-run makes a new
  draft.
- **The App Store:** pause a phased release, or remove the version from sale, and submit a fixed
  build. The App Store cannot go back to an earlier build.

## Evidence

For the part report of a release, keep:

- the release workflow run's address, with both jobs' logs: the release check's per-check lines and
  timing, the image size, and Apple's notarization submission IDs and statuses;
- the published release's `toolchain.txt` (tag, commit, build number, Xcode, Swift, macOS, XcodeGen)
  and `FocusBar-<version>.dmg.sha256`;
- the output of the three commands in step 5 above, and what the clean-account install showed.
