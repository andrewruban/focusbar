---
status: Draft
owner: "Andrii R"
reviewers: ["Tech Lead", "Security Lead"]
updated_at: "2026-12-20"
feature_size: "M"
target_surfaces: [desktop-app, cli]
---

# Software Architecture Document — release-packaging

## 1. Introduction and goals

**Intent.** Make FocusBar something an Engineer can download and install, and make publishing it
one checked act for the Maintainer (spec §1, §2). The app gets an original icon. A set of release
scripts builds FocusBar in Release configuration, signs it, puts it in a disk image and runs one
release check over the result. The scripts work in two modes. The **test build** is ad hoc, needs
no credentials, and runs on any Mac and in the gate. The **signed release** uses the Developer ID
and the hardened runtime, is notarized and stapled, and needs the Maintainer's credentials. A
release workflow that runs only for the Maintainer's version tag calls those same scripts and
leaves a draft release. The gate gains checks that prove FocusBar's claims about itself: the
shipped code has no network or logging, the documents name only what exists, the icon matches its
master, and the release workflow is pinned and protected. The App Store is prepared, not submitted.
That means a listing draft, a privacy policy, a support page and the runbook's steps.

**Top-3 quality goals (full scenarios in §10):**

1. **Nothing unchecked reaches an Engineer.** Only the Maintainer's tag on a merged commit can
   release, and a tag never falls back to a test build. What ships is sandboxed, has exactly the
   declared entitlements, is signed and notarized, and carries the expected version (spec AC-02,
   AC-04, AC-05, AC-07).
2. **Every claim is proved by a check in the gate.** The privacy policy, listing, runbook and
   install guide, the icon, and the workflow's pins are all checked in the gate. None of them
   depends on a promise in prose (spec AC-05, AC-08, AC-09, AC-12, AC-13).
3. **One path, checkable without the account.** The test build and the signed release run the same
   scripts and the same release check, so the parts that need no account are exercised in every
   gate run. Only the steps that need Apple wait for the Maintainer (spec AC-06, AC-07, §6).

**Stakeholders.**

| Role | Interest | Sign-off owner? |
|---|---|---|
| Engineer | Downloads, installs and opens FocusBar with no warning; keeps their data on upgrade | No |
| Maintainer — Andrii R (owner) | Publishes with one tag and one draft; holds the account and the credentials; every author's decision here can be reopened | Yes |
| Tech Lead | SAD approval; `FocusCore` untouched; the gate stays `make vet && make test` | Yes |
| Security Lead | The credential boundary in a public repository (spec §6.1: review required) | Yes |
| Apple notary service and App Review (external) | A hardened, timestamped, sandboxed build; a privacy policy address; a truthful privacy answer | No |

<!-- Decision overrides (¶4) — none. -->

## 2. Constraints

**Technical.**
- macOS 14.0+ deployment target; Swift 6; XcodeGen generates the project from `project.yml`. The
  development machine runs Xcode 27.3 (`xcodebuild -version`, 2026-12-20). The CI runner image
  `macos-26` defaults to Xcode 26.6 (run 50638134321's toolchain step). The gate passes with both.
  `ci.yml`'s header still calls the runner's 26.x line "the line the app is developed with", which
  is stale; this slice corrects that comment. The release pins Xcode 26.6, the version the hosted
  gate tests with (ADR-0005).
- `project.yml` turns code signing off for every build (`CODE_SIGNING_ALLOWED: "NO"`). The gate's
  test host relies on that. `make run` signs ad hoc only so that the App Sandbox takes effect.
- The app declares one entitlement, `com.apple.security.app-sandbox` (`FocusBar.entitlements`). Its
  bundle identifier is `com.focusbar.app`, its version `MARKETING_VERSION` (0.6.0) and its build
  number `CURRENT_PROJECT_VERSION` (1). `Info.plist` reads both from those settings.
- **No third-party dependencies** (CLAUDE.md). That excludes updater frameworks, DMG-layout tools
  and release-automation suites. What the scripts use ships with macOS or with Xcode and its command
  line tools: `xcodebuild`, `codesign`, `hdiutil`, `notarytool`, `stapler`, `spctl`, `security`,
  `plutil`, `assetutil`, `ditto`, `shasum`, `swift` and `python3`. `python3` is used only for
  comparing property lists and reading `notarytool`'s JSON output, with its standard library and
  `-I`. There are two exceptions:
  - XcodeGen, which the gate already needs. The release workflow installs it at an exact version,
    checked against a SHA-256 sum.
  - The GitHub CLI (`gh`), used only by `draft-release.sh` in the release job. It is part of the
    hosted runner's image, like the operating system, so the workflow does not install it and AC-05's
    "each tool it installs" does not reach it. It never sees the Apple credentials, only the job's
    own repository token, and the toolchain file records its version. The release suite replaces
    it with a stand-in.
- Release scripts run under macOS's `/bin/bash`, which is version 3.2. They avoid features added
  after it (associative arrays, `mapfile`).
- The repository is public (since 2026-12-20). Any workflow file pushed to any branch runs with the
  repository's plain secrets. That is why the credentials must not be plain repository secrets
  (CONTEXT).

**Organisational.**
- Month 6 slice 4 of 4. The author works under the owner's standing instruction (2026-12-17) to take
  the recommended option, and the owner's 2026-12-20 instruction to keep going until the app is
  ready. Merging to `main`, tags, the Apple Developer account, notarization and App Store submission
  stay the Maintainer's.
- Stacked on `sdd/first-run-onboarding` (PR #2), which is stacked on `sdd/global-hotkeys` (PR #1).
- The author has no Developer ID. Everything that needs one is built to run, is tested up to the
  point where Apple is called, and is reported as unmeasured until the Maintainer's first tag.

**Conventions.**
- The gate is `make vet && make test`. This slice adds a third suite to `make test`, the release
  suite (ADR-0006).
- Swift Testing for app-bundle tests. Structural scans follow `KeyPrivacyTests`, which reads the
  sources relative to `#filePath` and ignores `//` comments.
- Comments cite symbols, never line numbers. Commits carry `SDD-Task` / `SDD-AC` trailers.

**Regulatory.**
- Apple's notarization requires the hardened runtime, a secure timestamp, and no
  `com.apple.security.get-task-allow` entitlement in a distributed build.
- App Store Connect requires a privacy policy address for every app, a privacy answer, and an export
  compliance answer. FocusBar uses no encryption of its own.

## 3. Context and scope

FocusBar is a single-user, local-only menu-bar timer. This slice adds no runtime behaviour to the
app beyond its icon and two `Info.plist` keys. Its system boundary is the release path: the
Maintainer's Mac, the repository and its automation, Apple's notary service, and the Engineer's Mac,
where macOS decides whether to open what was downloaded.

<!-- brownfield: explorer scan not re-run — the repo map and the probes of 2026-12-20 suffice:
a Release build with ad-hoc signing and the hardened runtime takes 17 s on the development machine
(`xcodebuild build -configuration Release … CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=-
ENABLE_HARDENED_RUNTIME=YES`). It produces a universal (x86_64 arm64) 5.3 MB app whose signed
entitlements include `com.apple.security.get-task-allow`, which Xcode injects and notarization
rejects. The app has no `Contents/Resources` because there is no asset catalog. `hdiutil create …
-format UDZO` makes a 1.4 MB image in 5 s. `spctl --assess` rejects the ad-hoc app, as expected.
`docs/deployment/README.md` names `scripts/release/build-dmg.sh` and `ExportOptions.plist`, neither
of which exists, and an appcast. CI installs XcodeGen with an unpinned `brew install` (2.49.1 on
2026-12-20). -->

**External systems (in / out):**

| Actor or system | Type | Interaction |
|---|---|---|
| Engineer | Person | Downloads the disk image from the release page, drags FocusBar to Applications, opens it; reads the install guide, privacy policy and support page |
| Maintainer | Person | Raises the version in a release PR, merges it, pushes the version tag, approves the release run, publishes the draft; runs a test build locally; does the one-time account and repository setup |
| Repository automation (GitHub Actions) | System (external) | Runs CI on pull requests, and the release workflow on a version tag; holds the release environment and its secrets |
| Release page host (GitHub Releases) | System (external) | Holds the draft release and, once published, serves the image to Engineers |
| Apple notary service | System (external) | Receives the signed app and image, returns accepted or rejected with a log |
| Apple timestamp service | System (external) | Countersigns each Developer ID signature with a secure timestamp |
| macOS on the Engineer's Mac (Gatekeeper, container manager) | System (external) | Assesses the downloaded app; may ask once before a newly signed FocusBar opens its existing container |
| App Store Connect | System (external) | Prepared for only: the listing, privacy answers and addresses the Maintainer will enter |

**C4 Context (L1):**

```mermaid
C4Context
    title release-packaging — System Context

    Person(engineer, "Engineer", "Downloads and installs FocusBar")
    Person(maintainer, "Maintainer", "Holds the account — tags, approves, publishes")
    System(focusbar, "FocusBar release path", "Release scripts, release workflow, app with icon, documents")
    System_Ext(actions, "Repository automation", "CI and the release workflow — release environment")
    System_Ext(releases, "Release page host", "Draft and published releases")
    System_Ext(notary, "Apple notary service", "Notarization and tickets")
    System_Ext(tsa, "Apple timestamp service", "Secure timestamps")
    System_Ext(macos, "macOS on the Engineer's Mac", "Gatekeeper, container manager")
    System_Ext(asc, "App Store Connect", "Listing, prepared only")

    Rel(maintainer, actions, "Pushes the version tag, approves the run")
    Rel(actions, focusbar, "Runs the gate and the release scripts")
    Rel(focusbar, notary, "Submits the app and the image")
    Rel(focusbar, tsa, "Timestamps signatures")
    Rel(focusbar, releases, "Creates the draft")
    Rel(maintainer, releases, "Publishes the draft")
    Rel(engineer, releases, "Downloads the image")
    Rel(engineer, macos, "Opens FocusBar")
    Rel(maintainer, asc, "Enters the prepared listing")
```

## 4. Solution strategy

**Target surfaces.** `desktop-app`, the existing FocusBar app target. It gains an asset catalog with
the icon, plus `LSApplicationCategoryType` (Productivity) and `ITSAppUsesNonExemptEncryption` (no)
in `Info.plist`. Its UI architecture is unchanged and there is no new window, so no UI decision
arises. `cli`, the release scripts under `scripts/release/`, used by the Maintainer, the gate and the
release workflow. Two surfaces, but the second is a set of build scripts beside the app, not a
second product. The surface choice crosses no blast-radius line beyond the ADRs below.

**Top strategic choices (the seeds for ADRs):**

1. **One set of release scripts drives both modes.** The test build and the signed release run the
   same build, image and check scripts. The workflow is a thin caller that adds only what needs
   the runner: the pinned toolchain, the temporary keychain, the secrets and the draft. Whatever
   the gate exercises in test mode is what the tag runs (ADR-0001).
2. **Sign at build time with build-setting overrides.** `project.yml` stays unsigned for the gate's
   test host. The build script passes `CODE_SIGNING_ALLOWED=YES`, `CODE_SIGNING_REQUIRED=YES`,
   the identity (Developer ID or `-`), `ENABLE_HARDENED_RUNTIME=YES`, `CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO` (no
   `get-task-allow`), `OTHER_CODE_SIGN_FLAGS=--timestamp` for a signed release, and the build
   number. It does not use an archive and an export options file (ADR-0002).
3. **Notarize with `notarytool`.** CI uses an App Store Connect API key from the release
   environment; the Maintainer's Mac uses a Keychain profile. The app is notarized and stapled
   first. The image is then built around the stapled app, signed, notarized and stapled, so
   both work offline (ADR-0003).
4. **The version comes from the source; the build number from history.** The tag must equal
   `MARKETING_VERSION` character for character. The build number is the commit count of the built
   commit, stamped in at build time, the same for every build of that commit (ADR-0004).
5. **The release workflow is protected in three layers.**
   - It triggers only on the version-tag pattern `v[0-9]+.[0-9]+.[0-9]+`.
   - The job that uses credentials names a protected `release` environment. The environment admits
     only tags matching `v*.*.*`; its deployment rules use glob syntax, so exactness comes from the
     trigger and from `lib.sh`'s tag check. It also needs the Maintainer's approval.
   - A credential-free gate job runs before it. It checks that the tagged commit is on
     `origin/main` and that the tag matches the version, then runs the whole gate.
   - A repository tag rule lets only the Maintainer create, move or delete `v*` tags.
   - Every job, the credentialed one included, selects Xcode and installs XcodeGen through one
     script holding the exact pins, so the shipped app is built with the toolchain the gate tested.
     Every action is pinned by commit (ADR-0005).
6. **Claims are checked in the gate in two layers.** App-bundle Swift tests scan sources and
   documents (the privacy claims, the runbook, the install guide, the listing, the workflow).
   A shell release suite, `make test-release`, now part of `make test`, makes a real test build
   and runs the release check on it and on deliberately broken copies (ADR-0006).
7. **The privacy policy and the support page are files on the public repository's main line.**
   They live at `PRIVACY.md` and `SUPPORT.md`, and their file addresses go into the listing, so the
   gate can map each address to a file (ADR-0007).

**Decided inline (below the ADR gate).**
- **The disk image is plain.** It is a compressed HFS+ image named "FocusBar", holding the app, an
  `Applications` symbolic link and a plain-text read-me whose file name is the drag instruction.
  It has no background picture or Finder layout script. A layout script needs Finder automation,
  which fails on a headless runner. The plain image is reversible, touches one script, and meets
  AC-01 as written.
- **The icon** is drawn by one committed Swift script, `scripts/release/make-app-icon.swift`, using
  Core Graphics. It renders each of the ten PNGs of `App/FocusBar/Assets.xcassets/AppIcon.appiconset`
  directly at its pixel size, not by downscaling one image.
  - Its `--check` mode renders again in memory and compares each committed PNG pixel by pixel. A
    size fails if any colour or alpha channel of any pixel differs by more than 48 of 255, or if more
    than 1% of its pixels differ by more than 8 of 255.
  - The bound is there because the development Mac (macOS 27.3) and the hosted runner (macOS 26.7.3)
    may anti-alias edges slightly differently. Anti-aliasing moves edge pixels by a few levels. A
    moved or recoloured shape changes whole regions by far more. Spec AC-12 is clarified to name
    this tolerance.
  - `project.yml` sets `ASSETCATALOG_COMPILER_APPICON_NAME: AppIcon`. The asset compiler then adds
    `CFBundleIconName` and `CFBundleIconFile` to the built `Info.plist`.
  - A probe with Xcode 27.3 on 2026-12-20 showed where the sizes land. The compiled `AppIcon.icns`
    holds only four of them (16, 32, 128 and 256 px). All ten are renditions in `Assets.car`. The
    release check therefore reads `Assets.car` with `assetutil --info`.
- **Open at login** stays as it is (spec §1). The read-me in the image and the install guide carry
  the instruction (AC-10).

## 5. Building block view

The app's layering is unchanged. The new code is shell and Swift scripts under `scripts/release/`,
one workflow, app-bundle tests, and documents. `FocusCore` and `FocusData` are untouched.

| Building block | Kind | Responsibility |
|---|---|---|
| `scripts/release/lib.sh` | shell library (new) | Shared functions: read `MARKETING_VERSION` from `project.yml`; check a tag (form, match — AC-03); the build number (AC-14); run a named step and stop naming it on failure (AC-04); never echo a credential |
| `scripts/release/build-app.sh` | script (new) | Release-configuration build into `.build/release/`, test or release mode, with the signing overrides and the build number (ADR-0002, ADR-0004) |
| `scripts/release/make-dmg.sh` | script (new) | Stages the app, the `Applications` link and the read-me; creates the compressed image; signs it with `--timestamp` in release mode |
| `scripts/release/check-release.sh` | script (new) | The release check (AC-07): signature and mode, exact entitlements, bundle identifier, icon (`CFBundleIconName` and the ten `AppIcon` renditions in `Assets.car`), version and build number, image contents and size. In `--stapled` mode it adds `stapler validate` on the app and the image, `spctl --assess --type execute` on the app, and `spctl --assess --type open --context context:primary-signature` on the image. It prints each check and its own timing |
| `scripts/release/setup-toolchain.sh` | script (new) | Holds the exact pins: Xcode by path (`DEVELOPER_DIR`), XcodeGen 2.49.1 by download and SHA-256 sum. Run by every job of the release workflow before anything builds; fails naming a missing Xcode or a sum mismatch (AC-05) |
| `scripts/release/test-build.sh` | script (new), `make test-build` | The Maintainer's one command (AC-06): build, image named as a test build, check, closing message |
| `scripts/release/release.sh` | script (new) | The signed release, end to end, for a tag: credentials present, build, check, notarize and staple the app, image, sign, notarize and staple it, check again, checksum and toolchain file (AC-02, AC-04) |
| `scripts/release/ci-keychain.sh` | script (new) | CI only: a temporary keychain with the Developer ID imported from the release environment; deleted at the end of the job whatever happened |
| `scripts/release/draft-release.sh` | script (new) | Creates the draft release, or replaces a draft an earlier run made for the tag; stops if the tag's release is published (AC-02) |
| `scripts/release/make-app-icon.swift` | script (new), `make app-icon` | The icon master: writes the ten PNGs, or `--check`s them (AC-12) |
| `scripts/release/tests/run.sh` | shell test suite (new), `make test-release` | Builds one test build and runs the release check on it and on broken copies; unit-tests `lib.sh`, `draft-release.sh` (with a stand-in `gh`) and the notarize step (with a stand-in `xcrun`); runs the icon check (ADR-0006) |
| `.github/workflows/release.yml` | workflow (new) | Version-tag trigger. `gate` job: main-line check, tag check, `setup-toolchain.sh`, `make vet && make test`. `release` job in the `release` environment: `setup-toolchain.sh`, keychain, `release.sh`, `draft-release.sh`, keychain teardown (ADR-0005) |
| `App/FocusBar/Assets.xcassets` | asset catalog (new) | `AppIcon`, ten sizes |
| `App/FocusBar/Info.plist`, `project.yml` | app config (extended) | Category and export-compliance keys; `ASSETCATALOG_COMPILER_APPICON_NAME` |
| `ShippedCodePrivacyTests` | app-bundle test (new) | AC-08: no networking, analytics or logging API in `App/FocusBar` or `Packages/*/Sources`; no package dependencies outside the repository |
| `ReleaseWorkflowTests` | app-bundle test (new) | AC-05: trigger, environment, main-line check, every `uses:` pinned by a 40-hex commit, every job running `setup-toolchain.sh` before it builds, `setup-toolchain.sh` naming an exact Xcode path and an XcodeGen version with its sum, no credential in a `run:` line, full history fetched |
| `ReleaseDocumentsTests` | app-bundle test (new) | AC-09, AC-13: runbook names exist; install guide headings; listing placeholders, feature traces and addresses; privacy policy states the three claims |
| `AppIconTests` | app-bundle test (new) | AC-12: the built app names `AppIcon` (`CFBundleIconName`), and the asset catalog lists the ten sizes, each a PNG of its exact pixel size |
| `docs/deployment/README.md` | runbook (rewritten) | Maintainer setup, test build, tag release, App Store steps, rollback, evidence; names only what exists |
| `docs/user-guide/install.md` | guide (new) | Install from the image, first open, open at login needs Applications, macOS's question about existing data |
| `PRIVACY.md`, `SUPPORT.md` | public pages (new) | The privacy policy and the support page (ADR-0007) |
| `docs/app-store/listing.md` | listing draft (new) | Name, subtitle, description traced to specs, keywords, category, privacy and age-rating answers, addresses, screenshot list |
| `Makefile` | build wiring (extended) | `test` gains `test-release`; new `test-build`, `app-icon` |

**C4 Container (L2):**

```mermaid
C4Container
    title release-packaging — containers

    Person(maintainer, "Maintainer", "Tags, approves, publishes")
    System_Boundary(repo, "FocusBar repository") {
        Container(app, "FocusBar app", "Swift, SwiftUI + AppKit", "desktop-app — gains the icon asset catalog")
        Container(scripts, "Release scripts", "bash 3.2 + one Swift script", "cli — build, image, release check, release, draft, icon master")
        Container(workflow, "Release workflow", "GitHub Actions", "Version tag only — gate job, then release job in the release environment")
        Container(gate, "Gate", "make vet && make test", "Packages, app bundle with the new structural tests, release suite")
        Container(docs, "Documents", "Markdown", "Runbook, install guide, privacy policy, support page, listing draft")
    }
    System_Ext(notary, "Apple notary service", "Notarization")
    System_Ext(releases, "Release page host", "Draft release")

    Rel(maintainer, workflow, "Pushes the tag, approves the run")
    Rel(maintainer, scripts, "Runs a test build")
    Rel(workflow, gate, "Runs on the tagged commit")
    Rel(workflow, scripts, "Calls in release mode")
    Rel(gate, scripts, "Runs in test mode and on broken copies")
    Rel(gate, docs, "Checks names, headings, addresses, claims")
    Rel(gate, app, "Scans the shipped sources")
    Rel(scripts, app, "Builds, signs, packages")
    Rel(scripts, notary, "Submits app and image")
    Rel(scripts, releases, "Creates or replaces the draft")
```

## 6. Runtime view

### A version tag becomes a draft release

The main flow (spec AC-02). Precondition: the Maintainer has stored the credentials in the `release`
environment, merged the release PR that raised `MARKETING_VERSION`, and pushed the matching version
tag on the merged commit.

```mermaid
sequenceDiagram
    actor M as Maintainer
    participant W as Release workflow
    participant G as gate job
    participant R as release job (release environment)
    participant S as Release scripts
    participant A as Apple notary service
    participant H as Release page host

    M->>W: push version tag on the merged commit
    W->>G: start (no credentials)
    G->>G: check the tagged commit is on origin/main
    G->>G: check tag equals MARKETING_VERSION
    G->>G: setup-toolchain.sh (pinned Xcode and XcodeGen), make vet && make test
    G-->>W: gate passed
    W->>M: release environment waits for approval
    M->>W: approve
    W->>R: start with the environment's secrets
    R->>R: setup-toolchain.sh, the same pinned Xcode and XcodeGen
    R->>R: temporary keychain with the Developer ID
    R->>S: release.sh tag
    S->>S: build signed (Developer ID, hardened runtime, timestamp, build number)
    S->>S: release check on the signed app
    S->>A: submit the app, wait
    A-->>S: accepted
    S->>S: staple the app, build and sign the image
    S->>A: submit the image, wait
    A-->>S: accepted
    S->>S: staple the image, release check in stapled mode, checksum, toolchain
    R->>S: draft-release.sh tag
    S->>H: create the draft with image, checksum, toolchain
    R->>R: delete the temporary keychain (always)
    M->>H: read the draft, publish
```

Postcondition: a draft release for the tag with the image, its checksum and the toolchain file.
Nothing is published.

### Flows added by `sequences`

Added 2026-12-20, one flow for each remaining runtime path in spec §4–§5. The seed flow above is
unchanged. Participants are the building blocks of §5 and the external systems of §3.

### A test build on the Maintainer's Mac

```mermaid
sequenceDiagram
    actor M as Maintainer
    participant T as test-build.sh
    participant L as lib.sh
    participant B as build-app.sh
    participant D as make-dmg.sh
    participant C as check-release.sh

    Note over M,T: no release credentials — the runbook says to run the gate first
    M->>T: make test-build
    T->>L: version from project.yml, build number from the commit count
    T->>B: build in test mode (ad hoc, hardened runtime, no injected entitlements)
    B-->>T: FocusBar.app
    T->>D: image named as a test build, not for distribution
    D-->>T: disk image
    T->>C: check in test mode, expecting the source version and that build number
    alt every check passes
        C-->>T: one line per check, size, own timing
        T-->>M: image path, total time, not for distribution, a signed release needs the credentials
    else a check fails
        C-->>T: the failed check named
        T-->>M: stopped at the release check, naming the check
    end
```

### A tag that does not match, or is not a version tag

```mermaid
sequenceDiagram
    actor M as Maintainer
    participant W as Release workflow
    participant G as gate job
    participant L as lib.sh

    alt the tag does not have the version-tag form, for example v1.0.0-rc1 or v1.0
        M->>W: push the tag
        Note over W: the trigger pattern does not match, so no run starts and no draft is made
    else a version tag
        M->>W: push the tag
        W->>G: start (no credentials)
        G->>L: compare the tag, without its v, with MARKETING_VERSION
        alt they differ
            L-->>G: stop, naming both numbers and that the release PR must raise the version
            G-->>W: failed before building — the release job never starts, no draft
        else they match
            L-->>G: continue to the gate
        end
    end
```

### Missing, expired or rejected credentials, and a re-run

```mermaid
sequenceDiagram
    participant R as release job
    participant S as release.sh
    participant A as Apple notary service
    participant P as draft-release.sh
    participant H as Release page host

    R->>S: release.sh tag
    alt no Developer ID identity in the keychain, or it is expired or revoked
        S-->>R: stopped at signing, with the reason — nothing built is kept
    else notarization credentials missing or refused
        S-->>R: stopped at notarizing the app, with the reason
    else Apple rejects the app
        S->>A: submit the app
        A-->>S: Invalid
        S->>A: fetch the submission log
        S-->>R: stopped at notarizing the app, with Apple's issue summaries
    else Apple rejects the image
        S->>A: submit the image
        A-->>S: Invalid
        S-->>R: stopped at notarizing the disk image, with Apple's issue summaries
    else every step passes
        S-->>R: stapled image, checksum, toolchain file
        R->>P: draft-release.sh tag
        P->>H: is there a release for the tag?
        alt it is published
            P-->>R: stopped, naming the published release — nothing changed
        else a draft from an earlier run exists
            P->>H: delete that draft, then create the draft with the three files
        else none
            P->>H: create the draft with the three files
        end
    end
    Note over R,H: a stopped run uploads nothing, so no partial draft exists — the temporary keychain is deleted in every case
```

### Runs that are not the Maintainer releasing a merged commit

```mermaid
sequenceDiagram
    actor X as Someone else, or a branch
    actor M as Maintainer
    participant CI as CI workflow
    participant W as Release workflow
    participant G as gate job
    participant E as release environment

    alt a pull request, a fork, or a workflow changed on a branch
        X->>CI: push or open a pull request
        CI->>CI: make -k test, no environment, no release secret
        Note over CI: the release environment admits only version-tag refs, so no secret reaches it
    else a version tag pushed by someone other than the Maintainer
        X->>W: create a version tag
        Note over X,W: the repository's tag rule refuses tags not made by the Maintainer
        W->>G: (if the rule is not yet set) the gate job runs without credentials
        G-->>W: passed
        W->>E: the release job asks for the environment
        E->>M: approval requested
        Note over E: not approved, so the job never starts and no secret is released
    else the Maintainer tags a commit that is not on the main line
        M->>W: push the version tag
        W->>G: start (no credentials)
        G->>G: is the tagged commit an ancestor of origin/main?
        G-->>W: no, so stop naming the commit — the release job never starts
    end
```

### Installing from the disk image

```mermaid
sequenceDiagram
    actor U as Engineer
    participant H as Release page host
    participant I as Disk image
    participant K as macOS (Gatekeeper)
    participant F as FocusBar

    U->>H: download the image
    U->>I: open it
    Note over I: FocusBar, the Applications link and the read-me whose name says to drag FocusBar there — nothing runs
    alt the Engineer drags FocusBar to Applications and opens it from there
        U->>K: open FocusBar
        K->>K: valid Developer ID signature, stapled ticket, so no network needed
        K-->>U: macOS's one-time downloaded-from-the-Internet confirmation only
        K->>F: launch
        F-->>U: its icon — the welcome on a first launch
    else the Engineer opens FocusBar from the image or from Downloads
        U->>F: open, then turn on open at login
        Note over F: unchanged behaviour — the read-me and the install guide say open at login needs FocusBar in Applications
    end
```

### Upgrading keeps the data

```mermaid
sequenceDiagram
    actor U as Engineer
    participant K as macOS (container manager)
    participant F as FocusBar (signed release)
    participant S as Stored data in the container

    Note over U,S: history and settings were made by an earlier sandboxed build with the same bundle identifier
    U->>F: install the signed release, open it
    F->>K: open the com.focusbar.app container
    opt the container was made by a build with another signature
        K->>U: ask once whether to let FocusBar open its data
        alt the Engineer allows it
            U-->>K: allow
        else the Engineer refuses
            U-->>K: do not allow
            K-->>F: access denied
            F->>F: store cannot be opened, so run in memory for this session
            F-->>U: the existing could-not-save notice — the stored data is left as it was
        end
    end
    K-->>F: access granted
    F->>S: open the store
    S-->>F: the same history and settings
```

### The gate's release checks on a pull request

```mermaid
sequenceDiagram
    actor D as Author of a change
    participant CI as CI workflow
    participant AB as App-bundle tests
    participant RS as Release suite
    participant C as check-release.sh

    D->>CI: open or update a pull request
    CI->>CI: make -k test (packages, app bundle, release suite)
    CI->>AB: ShippedCodePrivacyTests, ReleaseWorkflowTests, ReleaseDocumentsTests, AppIconTests
    alt shipped code gains network, analytics or logging
        AB-->>CI: fails naming the file, the call and the privacy claim it breaks
    else the workflow loses a pin, its environment, its main-line check, or prints a credential
        AB-->>CI: fails naming the step
    else the runbook names a missing file or make target, the install guide lacks a heading, or the listing has a placeholder, an untraced feature or an address with no file
        AB-->>CI: fails naming it
    else all pass
        AB-->>CI: passed
    end
    CI->>RS: make test-release
    RS->>RS: build one test build and its image
    RS->>C: check the good build
    C-->>RS: passes
    loop each broken copy (unsigned, extra entitlement, get-task-allow, no sandbox, other bundle id, no icon, wrong version, wrong build number, ad hoc checked as release, no Applications link, over the size limit)
        RS->>C: check the copy
        C-->>RS: fails naming that check
    end
    RS->>RS: make-app-icon.swift --check, lib.sh and draft-release.sh unit cases
    RS-->>CI: passed, or the failing case named
```

### Coverage

| Spec item | Where it is shown |
|---|---|
| US-01 Install from a download | Installing from the disk image |
| US-02 Publish a version with one tag | A version tag becomes a draft release · A tag that does not match · Missing, expired or rejected credentials · Runs that are not the Maintainer releasing |
| US-03 Check the packaging without an account | A test build on the Maintainer's Mac · The gate's release checks |
| US-04 Submit to the App Store from a prepared listing | The gate's release checks (the listing branch); the listing itself is a document, not a runtime flow |
| US-05 Know what happens to my data and where to get help | The gate's release checks (privacy branch); the policy and support page are documents |
| US-06 Keep my data when I upgrade | Upgrading keeps the data |
| US-07 Recognise FocusBar | Installing from the disk image (icon); The gate's release checks (icon check) |
| AC-01 | Installing from the disk image |
| AC-02 | A version tag becomes a draft release · Missing, expired or rejected credentials (re-run branch) |
| AC-03 | A tag that does not match, or is not a version tag |
| AC-04 | Missing, expired or rejected credentials |
| AC-05 | Runs that are not the Maintainer releasing a merged commit · The gate's release checks (workflow branch) |
| AC-06 | A test build on the Maintainer's Mac |
| AC-07 | A version tag becomes a draft release (both checks) · A test build · The gate's release checks (broken copies) |
| AC-08 | The gate's release checks (privacy branch) |
| AC-09 | The gate's release checks (listing branch) |
| AC-10 | Installing from the disk image (opened from the image or Downloads) |
| AC-11 | Upgrading keeps the data |
| AC-12 | Installing from the disk image (icon) · The gate's release checks (icon check) |
| AC-13 | The gate's release checks (runbook and install-guide branch) |
| AC-14 | A test build (build number from the commit count) · A version tag becomes a draft release (build number stamped); the rule itself is a pure function tested in the release suite — non-runtime |

## 7. Deployment view

Nothing runs on a server. The release path spans four places:

- **The Maintainer's Mac.** It holds the Developer ID in the login Keychain and a `notarytool`
  Keychain profile, and runs `make test-build`. It can run `scripts/release/release.sh` by hand as a
  fallback to the workflow.
- **A hosted macOS runner (`macos-26`).** It runs CI for each pull request, and the release
  workflow's two jobs for a version tag. Each job gets a fresh machine. The temporary keychain
  exists only inside the `release` job and is deleted in an `always()` step. Every checkout, in CI
  as in the release workflow, fetches the full history: `make test` includes the release suite,
  whose test build takes its build number from the commit count, and `lib.sh` refuses a shallow
  clone (ADR-0004). This design first left `ci.yml`'s one-commit checkout as it was; T8 found the
  gap before any run hit it and set `fetch-depth: 0`, which `ReleaseWorkflowTests` checks.
- **Apple's notary and timestamp services.** They are called only from the `release` job, or from
  the Maintainer's Mac.
- **The release page host.** It holds the draft until the Maintainer publishes it. Engineers
  download the published image from there and install it on their own Macs.

```mermaid
flowchart LR
    subgraph mac[Maintainer's Mac]
        kc[Login Keychain: Developer ID, notary profile]
        tb[make test-build]
    end
    subgraph runner[Hosted macOS runner]
        gate[gate job]
        rel[release job + temporary keychain]
    end
    env[(release environment: secrets, approval, version tags only)]
    notary[Apple notary service]
    host[Release page host]
    eng[Engineer's Mac]
    mac -- version tag --> gate
    gate --> rel
    env -. secrets after approval .-> rel
    rel --> notary
    rel -- draft --> host
    mac -- publish --> host
    host -- disk image --> eng
```

**Monitoring.** There is no telemetry, by design (spec AC-08). The workflow run is the record: each
step's log, the release check's per-check lines and timing, the image size, Apple's notarization
status and, on a rejection, Apple's log summary.

**Scaling thresholds.** None apply. One release at a time: the workflow's concurrency group is per
tag and does not cancel a run in progress. The image size limit is 25 MB, which the release check
enforces (spec §6); the probe image is 1.4 MB.

## 8. Crosscutting concepts

- **Credentials.** They live only in the Maintainer's Keychain and in the `release` environment.
  The notarization key is an App Store Connect team key with the Developer role, the least that
  notarization needs, so a leaked key cannot manage the account or its apps.
  Scripts take them from environment variables or the keychain and never echo them. Shell tracing
  (`set -x`) is never on in a release script. The workflow passes secrets only as step `env:`
  values, never into a `run:` line. `ReleaseWorkflowTests` checks both. The `.p12` and the `.p8`
  are written to the runner's temporary directory, used, and deleted with the keychain. The release
  check searches the mounted image for key-file markers and for the credential values present in
  the environment, without printing them.
- **Failure handling.** Every release script runs with `set -euo pipefail`. Each step runs through
  one `lib.sh` function that prints `▶ <step>` and, on failure, `✖ stopped at: <step> — <reason>`,
  then exits non-zero. No step has a fallback: a failed signing, notarization or check ends the run
  (spec AC-04). Nothing is uploaded until the last check has passed, so a stopped run leaves no draft.
- **One check, two modes.** `check-release.sh` decides the signature rule from `--mode test|release`
  and never from what it finds. An ad-hoc app checked as a release therefore fails the signature
  check and cannot pass as one.
- **Determinism.** The build number comes from the commit (`git rev-list --count HEAD`). The workflow
  checks out with full history so the count is complete. The version comes from `project.yml`. The
  toolchain file records the Xcode, Swift, macOS and XcodeGen versions and the commit.
- **Testing seams.** Scripts read the tools they stand in for tests from overridable variables:
  `XCRUN` for `notarytool` and `stapler`, `GH` for the release page host. The release suite puts
  stand-ins on those, never on the Maintainer's keychain. The suite never adds a keychain to the
  search list, never signs with a real identity, and never calls Apple or the release page host.
- **Privacy.** The app gains no code path. `ShippedCodePrivacyTests` makes "no network, no
  analytics, no logs" a gate failure, and the exact-entitlements check keeps network permissions
  out of the built app.

## 9. Architecture decisions

| # | Title | Status |
|---|---|---|
| [0001](adr/0001-drive-the-test-build-and-the-signed-release-from-one-set-of-release-scripts.md) | Drive the test build and the signed release from one set of release scripts | Accepted |
| [0002](adr/0002-sign-at-build-time-with-build-setting-overrides-keeping-the-project-unsigned.md) | Sign at build time with build-setting overrides, keeping the project unsigned | Accepted |
| [0003](adr/0003-notarize-and-staple-the-app-then-the-disk-image-with-notarytool.md) | Notarize and staple the app, then the disk image, with notarytool | Accepted |
| [0004](adr/0004-take-the-version-from-the-source-and-the-build-number-from-the-commit-count.md) | Take the version from the source and the build number from the commit count | Accepted |
| [0005](adr/0005-release-only-from-an-approved-version-tag-run-in-a-protected-environment-with-pinned-steps.md) | Release only from an approved version-tag run in a protected environment, with pinned steps | Accepted |
| [0006](adr/0006-check-release-claims-in-the-gate-with-structural-tests-and-a-release-suite.md) | Check release claims in the gate with structural tests and a release suite | Accepted |
| [0007](adr/0007-publish-the-privacy-policy-and-support-page-as-files-on-the-public-main-line.md) | Publish the privacy policy and support page as files on the public main line | Accepted |

## 10. Quality requirements

| Scenario | When | Then | How verified |
|---|---|---|---|
| Test build (spec §6, AC-06) | `make test-build` from a clean build folder | Checked image ≤ 10 min from the command to the checked image | The command's own timing on the development machine, reported as a developer-machine figure |
| Release check (spec §6, AC-07) | The check runs on a built app and image | ≤ 60 s; reported, not enforced | The check's own timing line, in the test build, the release suite and the release workflow's log |
| Tag to draft release (spec §6, AC-02) | The Maintainer pushes a version tag | ≤ 45 min, Apple's notarization wait included | The release workflow's run time; **unmeasured until the Maintainer's first tag** |
| Disk image size (spec §6) | The image is checked | ≤ 25 MB; over it the release check fails | The check prints the size; a release-suite case feeds the size check a limit below the image's size and expects a failure |
| Credentials exposed (spec §6, AC-05) | Any release run or test build | 0 in logs, builds, images, releases | `ReleaseWorkflowTests` (no credential in a `run:` line, no tracing); the release check's search of the mounted image; the platform's secret masking |
| Pull-request CI time added (spec §6) | A pull-request CI run | ≤ 5 min per run | The CI run's step timings compared with run 50636579606 |
| Icon (spec §6, AC-12) | A build, and the gate | All 10 sizes macOS asks for (16–512 pt at 1× and 2×), each a rendering of the one master | `AppIconTests` over the built app and the catalog; the release check's `Assets.car` renditions; the release suite's `make-app-icon.swift --check` within the §4 tolerance |
| Nothing unchecked ships (AC-04, AC-07) | A broken build reaches the release check | The check fails naming the failed check, for each break: unsigned, extra entitlement, `get-task-allow`, no sandbox, other bundle identifier, no icon, wrong version, wrong build number, ad hoc checked as a release, image without the Applications link, image too large | Release-suite cases over re-signed copies of one test build |
| Only the Maintainer's tag on a merged commit (AC-05) | Any run that is not that | No credential reaches it | `ReleaseWorkflowTests` over the workflow file; the environment and tag rule are repository settings, **unchecked until the Maintainer makes them** (runbook) |

## 11. Risks and technical debt

| Risk / debt | Severity | Mitigation / owner |
|---|---|---|
| Nothing that needs the Developer ID has run: real signing, notarization, stapling, Gatekeeper on a clean Mac, the release job itself | High | Built and tested up to the Apple boundary with stand-ins; first exercised by the Maintainer's first tag (or `release.sh` on their Mac) — owner Andrii R, due: before `v1.0.0` is published |
| Developer ID signing might add an entitlement key the exact-match check does not expect (a team identifier, for one), failing the first signed build | Medium | The check names the key; adding it to the allowed set is a reviewed change, never a silent loosening — owner Andrii R, due: first signed build |
| The two reset-latency benchmarks fail on most hosted-runner runs, and the release runs the whole gate | Open question | Spec §8 — owner Andrii R, due: before the first version tag |
| Container access after the switch from ad hoc to Developer ID (does macOS ask; does a refusal take the store-could-not-open path) | Open question | Spec §8 — owner Andrii R, due: the first signed build on the dogfood Mac |
| App Store name and bundle identifier availability | Open question | Spec §8 — owner Andrii R, due: before the first signed release |
| App Store as well as the direct download for `v1.0.0` (an App Store build is not covered by the scripts, ADR-0002) | Open question | Spec §8 — owner Andrii R, due: before `v1.0.0` is published |
| A warning when FocusBar runs from the disk image or Downloads | Open question | Spec §8 — owner Andrii R, due: after the first clean-account runs, before `v1.0.0` is published |
| The pinned Xcode can leave the runner image; the runner image itself cannot be pinned exactly | Low | The gate job fails loudly naming the missing Xcode; the toolchain file records what built each release; bump the pin in a reviewed PR |
| A future rewrite of `main`'s history could lower the commit count below an earlier release's build number | Low | Accepted (ADR-0004, Negative); the history rewrite of 2026-12-20 predates every release |
| `make test` grows by one Release build and the release suite | Low | Spec §6 caps it at 5 min per CI run; measured at ship |
| The icon's tolerance (48 of 255 on any pixel, 8 of 255 on over 1% of pixels) could hide a faint recolouring | Low | A moved, added or removed shape exceeds it; a deliberate change regenerates the PNGs in the same commit; the bound is re-measured on the hosted runner when the suite first runs there |
| The credentialed job trusts the hosted runner's image (operating system, `gh`) | Low | Not installable at an exact version; recorded in the toolchain file of every release |
| macOS 26 and later may draw an icon from an asset catalog in a system container (its newer icon format is a layered Icon Composer file); FocusBar's icon is a flat asset-catalog `AppIcon`, which Apple still supports for every release the app targets | Low | Seen only on a real macOS 26+ Mac; checked with the clean-account runs, and an Icon Composer variant added if the system container looks wrong — owner Andrii R, due: before `v1.0.0` is published |
| Spec AC-12 lists "the About panel" among the places the icon shows, but FocusBar has no About item (its app menu holds Settings… and Quit FocusBar) | Low | Found at T11; the icon reaches every other place AC-12 lists. Whether to add an About item is the Maintainer's call — owner Andrii R, due: with the review of this slice |

## 12. Glossary

See [CONTEXT](./CONTEXT.md): Maintainer, release credentials, version tag, build number, signed
release, test build, disk image, release check, draft release. It also links the glossaries for the
Engineer, open at login and the welcome.
