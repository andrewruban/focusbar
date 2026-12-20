---
status: Draft
owner: "Andrii R"
reviewers: ["Tech Lead", "Security Lead"]
updated_at: "2026-12-20"
feature_size: "M"
---

# Spec — release-packaging

> **Glossary:** [CONTEXT](./CONTEXT.md) — feature-scoped (Maintainer, release credentials, version
> tag, signed release, test build, disk image, release check, draft release). The Engineer is
> canonical in `docs/features/timer-core/CONTEXT.md`; open at login in
> `docs/features/app-chrome-settings/CONTEXT.md`; the welcome in
> `docs/features/first-run-onboarding/CONTEXT.md`.
> **Reference module / docs / channels used:** `focusbar_v1_plan.md` §9 (App Store readiness) ·
> `ROADMAP.md` Month 6 (DevOps, Docs, Evidence) · `docs/deployment/README.md` (the runbook this slice
> replaces) · `project.yml` (signing settings, `MARKETING_VERSION`, `CURRENT_PROJECT_VERSION`) ·
> `App/FocusBar/Info.plist` · `App/FocusBar/FocusBar.entitlements` · `Makefile` (`run`, which
> already signs ad hoc so the App Sandbox takes effect) · `.github/workflows/ci.yml` ·
> `docs/features/first-run-onboarding/spec.md` §8 (its first question is due at this spec).

## 1. Context

**What we're solving.** FocusBar `v1.0.0` is feature-complete on its branches — the settings
window's App section, the global shortcuts and the welcome are reviewed — but there is nothing an
Engineer could download. There is no app icon: Finder, the Dock and the app switcher show a blank
generic one. The deployment runbook names a disk-image script and an export file that do not exist,
and an appcast that would make FocusBar contact a server, against its promise of no network. No
build has ever been signed with a Developer ID: `project.yml` turns signing off, so the App Sandbox
FocusBar promises takes effect only in the ad-hoc-signed `make run` build. There is no privacy
policy or support page, both required for an App Store listing. The Maintainer — the owner, who
holds the Apple Developer account — would have to assemble all of it by hand on release day.

**Why now.** Release packaging is the fourth and last slice of Month 6, the `v1.0.0` launch
(`ROADMAP.md`: code-sign, notarization, disk image, App Store Connect submission, a release pipeline,
the deployment runbook, a complete user guide — here, its install page — a privacy policy and a
support URL). The first three slices are shipped on
their branches. The author cannot use the Maintainer's account, so this slice prepares everything
that can be built and checked without it, and makes the steps that need it a single, checked action
for the Maintainer.

**The committed approach.** A direct download first: a disk image that shows FocusBar beside the
Applications folder, signed with the Maintainer's Developer ID, notarized and stapled — the app and
the image both. A version tag pushed by the Maintainer starts it. The release workflow runs the gate,
builds, signs, notarizes, runs the release check on what it built, and leaves a draft release with
the image and its checksum for the Maintainer to publish. Without the release credentials nothing is
signed: the Maintainer, or the author, can still make a test build on their own Mac and run the same
release check, but a tag never falls back to one. The App Store is prepared, not submitted: a listing
draft, a privacy policy and a support page at stable addresses in the public repository, and the
runbook's App Store steps. FocusBar gets an original icon.

Three inputs shaped this. The competitive scan found that comparable free menu-bar timers ship a
bare release with no drag-to-Applications image and no privacy page, and that on recent macOS an
un-notarized app opens only after the Engineer approves it in System Settings, then confirms again
with a password. Apple's App Store reference requires a privacy policy address for every Mac app, a
privacy answer of "does not collect data" only when no code collects any, and at least one 16:10
screenshot. The failure-mode pass found nine ways this goes wrong. The ones that reshaped the draft:
- turning signing on moves FocusBar's data to the sandbox container, and a changed bundle
  identifier would move it again, so an upgrading Engineer opens to an empty history (hence AC-11
  and the bundle-identifier invariant in AC-07);
- a tag whose credentials are missing or expired quietly producing an ad-hoc image that the
  workflow still attaches (hence AC-04: a tag never falls back);
- release credentials leaking from a workflow in a public repository (hence AC-05);
- a tag and the app disagreeing about the version, and the build number never rising (hence AC-03,
  AC-14);
- the disk image itself never notarized, because the old runbook stapled only the app (hence AC-02);
- the old runbook's appcast against the promise of no network (hence §3 and AC-08).

**Traceability.** `focusbar_v1_plan.md` §9: "App Sandbox enabled. No debug logs / secrets / API keys
in the bundle. Privacy policy URL + support URL. Privacy labels filled (v1 collects **no** data /
makes no network calls → simplest possible labels). App icon + Mac App Store screenshots. Concrete
description (result-oriented, not 'AI-powered productivity tool')." `ROADMAP.md` Month 6: "DevOps:
code-sign, notarization, DMG + appcast, App Store Connect submission, GitHub Actions release
pipeline. … Docs: `docs/deployment/` full runbook, `user-guide/` complete, privacy policy + support
URL."

The owner's only input to this run is the instruction to keep going until the app is ready
(2026-12-20). Every decision below was taken by the author without asking, under the owner's standing
instruction of 2026-12-17 to take the recommended option. They are recorded here so that none of
them reads as an owner decision; any of them can be reopened:

- **Direct download first; the App Store prepared, not submitted.** The App Store needs the
  Maintainer's account at every step, a name and bundle identifier that may be taken, and App Review;
  a notarized disk image needs only the account (§8).
- **No appcast and no updater.** An update check contacts a server, which breaks "no network" and
  the "does not collect data" privacy answer, and needs third-party code the project does not take.
  An Engineer updates by downloading the new image; the runbook's appcast is removed.
- **A tag never falls back to a test build.** Missing or failing release credentials stop the
  release.
- **The bundle identifier stays `com.focusbar.app`.** Changing it moves the sandbox container and
  strands every Engineer's data (§8 asks whether App Store Connect accepts it).
- **Open at login stays offered wherever FocusBar runs** (closing `first-run-onboarding` §8's first
  question with its default): the disk image and the install guide tell the Engineer to drag
  FocusBar to Applications first. Whether the welcome should also say it is re-asked after the
  clean-account runs (§8).
- **The version is not raised here.** The app's version is raised before the tag, as for
  `v0.6.0`; the release refuses a tag that disagrees with it (AC-03).

## 2. Goals

- An Engineer can download FocusBar, install it by dragging it to Applications, and open it without
  an "Open Anyway" step or any warning that macOS could not check it — and recognises it by its own
  icon.
- The Maintainer publishes a version by pushing one tag and reading one draft release; nothing on
  that path is done by hand, and nothing unsigned, unchecked or mis-versioned can reach the draft.
- Every claim FocusBar makes about its build — sandboxed, signed, collects nothing, no network — is
  one a check proves, in the build that ships; the listing names only shipped features, holds no
  placeholder, and points at pages that exist.

## 3. Non-goals

- **No updater, no appcast.** See §1: it would contact a server.
- **No App Store submission, account setup or notarization by the author.** They need the
  Maintainer's account; this slice makes them a documented, checked step.
- **No move-to-Applications prompt inside FocusBar.** It is new app behaviour after review of the
  feature slices; the disk image and the install guide carry the instruction (§8 re-asks).
- **No screenshots.** They need the running app on a clean account, which only the Maintainer runs;
  the runbook lists the ones the listing needs.
- **No version bump and no tag.** See §1.
- **No package-manager distribution** (a Homebrew cask, for one). One download path for `v1.0.0`.

## 4. User stories

### US-01: Install from a download

**As an** Engineer
**I want** to download FocusBar, drag it to Applications and open it
**So that** I can start using it without a warning that it may be harmful

### US-02: Publish a version with one tag

**As a** Maintainer
**I want** pushing a version tag to build, sign, notarize, check and stage the release for me
**So that** publishing is one deliberate act and nothing unchecked reaches Engineers

### US-03: Check the packaging without an account

**As a** Maintainer
**I want** to make and check a test build on my Mac without any release credentials
**So that** I can see the release is sound before I have, or use, the account

### US-04: Submit to the App Store from a prepared listing

**As a** Maintainer
**I want** the listing text, privacy answers, privacy policy, support page and steps ready
**So that** submitting is filling in a form, not writing it on release day

### US-05: Know what happens to my data and where to get help

**As an** Engineer
**I want** a privacy policy and a support page I can read before and after installing
**So that** I know FocusBar keeps everything on my Mac and where to report a problem

### US-06: Keep my data when I upgrade

**As an** Engineer who used an earlier build
**I want** my history and settings to be there after installing the release
**So that** upgrading never costs me my record of work

### US-07: Recognise FocusBar

**As an** Engineer
**I want** FocusBar to have its own icon wherever macOS shows an app
**So that** I can find it in Finder, the Dock and the app switcher

## 5. Acceptance criteria

### AC-01 (US-01) — happy path

**Given** an Engineer who has downloaded the disk image of a signed release
**When** the Engineer opens it, drags FocusBar onto the Applications shortcut it shows, and opens
FocusBar from Applications
**Then** the disk image shows FocusBar, the Applications shortcut and a line asking the Engineer to
drag FocusBar there, and nothing else runs; macOS opens FocusBar without asking the Engineer to
approve an app it could not check, also with no network connection; FocusBar shows its icon and
starts as on any launch (the welcome on a first launch)

### AC-02 (US-02) — happy path

**Given** the Maintainer has stored the release credentials with the repository, and the release
pull request that raised the app's version has been merged
**When** the Maintainer pushes the version tag for that version on the merged commit
**Then** FocusBar's release workflow runs the gate on the tagged commit, builds FocusBar and signs it
with the Maintainer's Developer ID and the hardened runtime, and runs the release check on the
signed app before anything is sent to Apple. It then has Apple notarize the app and staples the
ticket, puts it in a disk image that is signed, notarized and stapled too, and runs the release check
again on the stapled app and image. Only then does it create a draft release for the tag with the
disk image, its checksum, and the toolchain it was built with. Nothing is published: the Maintainer
reads the draft and publishes it. Nothing is uploaded until every check has passed, so a run that
stops leaves no draft; the Maintainer may run the workflow again for the same tag, and a re-run
replaces a draft an earlier run made for that tag but stops, naming it, if that tag's release is
already published

### AC-03 (US-02) — error

**Given** a version tag whose number differs from the version the app reports — `v1.0.0` on a
commit whose app still says 0.6.0, for example
**When** the Maintainer pushes it
**Then** the release stops before building, says both numbers and that the release pull request
must raise the app's version first, and creates no draft release. The numbers match only when they
are the same characters once the tag's leading `v` is removed — `v1.0` does not match 1.0.0, and the
app's version must itself be three whole numbers. A tag that starts with `v` but is not a version tag
(`v1.0.0-rc1`, for one) starts no release at all

### AC-04 (US-02) — error

**Given** a version tag pushed while a release credential is missing, expired or revoked, or while
Apple rejects the notarization
**When** the release workflow reaches the step that needs it
**Then** the release stops at that step and names it — signing, notarizing the app, or notarizing
the disk image — and, for a rejection, includes Apple's reason; it creates no draft release and
attaches nothing. It never falls back to a test build, so an image that macOS would warn about cannot
reach a draft release

### AC-05 (US-02, US-03) — authorization

**Given** work that is not the Maintainer releasing a merged commit — a pull request, a fork, a
change to the release workflow on a branch, a version tag pushed by anyone other than the Maintainer,
or a version tag on a commit that is not on the main line
**When** that work runs in the repository's automation
**Then** the release credentials are not available to it and no release is made: only the Maintainer
can cause a release, and only from a commit already merged into the main line. The credentials are
kept in the repository's release environment, which gives them only to a run for a version tag and
only after the Maintainer approves that run; a tag rule lets only the Maintainer create, move or
delete version tags; and the workflow stops, naming the commit, before any step that uses the credentials if the
tagged commit is not on the main line. So a workflow changed on a branch or in a pull request never
runs with the credentials, and a tag someone else pushed waits for an approval it does not get. Every
step the release workflow takes from outside the repository is fixed to one exact version that cannot
change under it — each action it uses by its full commit identifier, each tool it installs by an
exact version, and the Xcode it builds with by an exact version — and the gate fails naming any step
that is not. No credential is ever printed in a log or written into a build, a disk image or a
release. The gate checks what the repository holds: the workflow's trigger, environment, main-line
check, pinned steps and that it never prints a credential. The release environment and the tag rule
are repository settings; the runbook lists them as the Maintainer's setup, and they are reported as
unchecked until the Maintainer has made them

### AC-06 (US-03) — happy path

**Given** the Maintainer on their own Mac with no release credentials
**When** they run the one command the runbook names for a test build
**Then** a disk image is made whose name says it is a test build, its app signed only ad hoc, and
the release check runs on it and says, check by check, what passed; the command ends by saying that
the image is not for distribution and that a signed release needs the Maintainer's credentials. The
command does not run the gate — it checks packaging, not behaviour — and the runbook says to run the
gate first

### AC-07 (US-01, US-02, US-06) — domain invariant

**Given** any build of FocusBar about to leave the build step — a test build, or a signed release
before it is sent to Apple and again after its ticket is stapled
**When** the release check runs on it
**Then** it passes only if:
- the signature is valid — for a signed release, made by the Maintainer's Developer ID with the
  hardened runtime and a secure timestamp; for a test build, ad hoc;
- the App Sandbox is in effect, and the build's entitlements are exactly the ones FocusBar's
  entitlements file declares, key for key and value for value, with none added — including the ones
  the build tools add on their own unless told not to, such as permission for a debugger to attach;
- its bundle identifier is FocusBar's own, and it carries the icon;
- its version is the one expected — the tag's for a signed release, the one the source declares for
  a test build — and its build number is set;
- the disk image is no larger than the limit in §6;
- after stapling, the app and the disk image each carry their notarization ticket and macOS's own
  assessment accepts them.

Any failure stops the build and names the check that failed. **What ships is sandboxed, signed by the
Maintainer and is FocusBar.** A test build passes the same checks with an ad-hoc signature and no
notarization; its image's name says it is a test build, and it is never attached to a release

### AC-08 (US-05) — domain invariant

**Given** FocusBar's privacy policy, which says FocusBar collects no data, keeps everything on the
Engineer's Mac and makes no network connection, and the listing's privacy answer that it does not
collect data
**When** the code that ships in FocusBar — the app and the packages it builds from, not their tests —
gains a way to make a network connection, to send analytics or crash reports, or to write a log,
whether to the console or to macOS's log at any level
**Then** the gate fails and names the code and the claim it breaks; the entitlements check (AC-07)
keeps a network permission out of the built app. **The policy states only what a
check proves**: a change that needs the network has to change the policy, the listing's privacy
answer and the check together

### AC-09 (US-04) — cross-context

**Given** the App Store listing draft
**When** the Maintainer opens it to submit
**Then** it holds the name, subtitle, description, keywords, the Productivity category, the
privacy answer, the age rating answers, and the addresses of the privacy policy and the support
page; the description says what the Engineer gets, feature by feature, rather than calling
FocusBar a productivity tool, and every feature it names is traced to the feature spec that
describes it, in a feature folder of the repository that has a part report; it lists the screenshots
to take, at a size the store accepts, on a clean account. Each address is a file address on the
public repository's main line. The gate fails if the draft holds placeholder text — a word in angle
brackets, or "TBD", "TODO", "lorem" or "XXX" — names a feature without a trace or with a trace to a
spec that is not in the repository, or holds an address whose file does not exist in the repository

### AC-10 (US-01) — cross-context

**Given** an Engineer who opens FocusBar from the disk image, or from the Downloads folder, instead
of from Applications
**When** the Engineer turns on open at login there
**Then** nothing in FocusBar changes from today (open at login is offered wherever it runs —
`first-run-onboarding` §8, closed with its default); the disk image has already asked the Engineer
to drag FocusBar to Applications, and the install guide says that open at login needs FocusBar in
Applications and what to do if it was turned on from the disk image

### AC-11 (US-06) — cross-context

**Given** an Engineer whose history and settings were made by an earlier build that ran sandboxed —
an ad-hoc build made on their own Mac, a test build, or an earlier release
**When** the Engineer installs a signed release and opens it
**Then** FocusBar finds the same history and settings: the release keeps FocusBar's bundle
identifier, so it uses the same sandbox container; macOS may ask once whether to let the newly signed
FocusBar open its data, and the install guide says what that question means and to allow it. If the
Engineer refuses, FocusBar cannot open its stored data and takes its existing path for that case: it
runs for that session without saving and says so, and the stored data is left as it was. A build
whose bundle identifier differs never leaves the build step (AC-07). Data written by a build that
ran without the sandbox — a build from Xcode with signing off, which no Engineer was ever given — is
out of scope

### AC-12 (US-07) — happy path

**Given** a build of FocusBar from this slice on
**When** macOS shows FocusBar — in Finder, Launchpad, the Dock and the app switcher when the Dock icon
is on, the About panel, notifications, and the disk image
**Then** it shows FocusBar's own icon, drawn for FocusBar, at every size macOS asks for, from one
master drawing kept with the source so it can be regenerated. The gate renders the master again and
fails, naming the size, if a committed icon image does not match the rendering at that size within
the tolerance the design states, which absorbs only the anti-aliasing differences between macOS
versions

### AC-13 (US-02, US-04) — domain invariant

**Given** the deployment runbook and the install guide
**When** the gate runs
**Then** every script, file and command of FocusBar's that the runbook names exists in the
repository, and the gate fails naming any that does not. The runbook names them in code formatting;
the gate takes each code-formatted repository path and each make command from the runbook and checks
that the file or the make target exists. **The runbook names only what exists** — the old runbook
named a disk-image script and an export file that never did. The install guide exists and has a
section, each under its own fixed heading, for installing from the disk image, the first open, open
at login needing FocusBar in Applications, and macOS's question about existing data; the gate fails
naming a heading it lacks

### AC-14 (US-02, US-06) — domain invariant

**Given** two signed releases, the second made after the first
**When** the release workflow builds the second
**Then** its build number is greater than the first's, without the Maintainer setting it, so the
App Store accepts it and an Engineer's Mac sees it as newer; the build number is the same for
every build of the same commit. The build number is the count of commits in the history of the
commit being built — a commit merged later into the main line always has more — and a test build
gets its number by the same rule

## 6. Non-functional requirements

| Aspect | Target | Measurement |
|---|---|---|
| Test build (AC-06) | ≤ 10 min from the command to the checked image, from a clean build folder | the command's own timing, on the development machine; reported as a developer-machine figure |
| Release check (AC-07) | ≤ 60 s on a built app and image | the check's own timing, in the test build and in the release workflow's log; reported, not enforced — a timing limit would fail a release on a slow machine |
| Tag to draft release (AC-02) | ≤ 45 min, Apple's notarization wait included | the release workflow's run time; **unmeasured until the Maintainer's first tag** |
| Disk image size | ≤ 25 MB — over it, the release check fails (AC-07) | the release check prints it; test build on the development machine, then each release |
| Credentials exposed (AC-05) | 0 in logs, builds, images, releases | a check over the release workflow that it never prints a credential, plus the platform's secret masking; the test build's image searched for any credential-shaped string |
| Pull-request CI time added | ≤ 5 min per run — pull-request CI makes a test build and runs the release check and its own tests on it | the CI run's step timings, compared with run 50636579606 |
| Icon (AC-12) | all 10 sizes macOS asks for (16–512 pt at 1× and 2×), each a rendering of the one master | a check over the built app's icon, and the gate's re-rendering of the master compared with each committed image |

> What only the Maintainer's account can show — a real signature, notarization, Gatekeeper on a clean
> Mac, macOS's question about an existing container — is checked by the Maintainer and reported as
> unmeasured until it is. A figure from the development machine is labelled as such.

## 6.1 Security / privacy

- **Data classification:** Confidential, unchanged for the Engineer's data, which never leaves their
  Mac. The release credentials are secret: whoever holds them can publish software as the
  Maintainer.
- **Personal data touched:** None. The privacy policy states that FocusBar collects none.
- **AuthZ/AuthN impact:** One new boundary — the release credentials, kept in the repository's
  release environment and given only to a release run for a version tag the Maintainer approved, on
  a commit merged into the main line (AC-05). FocusBar still runs under the
  App Sandbox, now in every build that leaves the build step (AC-07), and makes no network call
  (AC-08).
- **Abuse cases:**
  - Code from a pull request or fork reaching the credentials: the release workflow never runs for
    either; the Maintainer pushes tags (AC-05).
  - A credential printed in a log or left in an artifact: never printed; the image is searched (§6).
  - A third-party step in the workflow changed under the Maintainer: each one is fixed to an exact
    version that cannot move, and the gate checks it (AC-05).
  - Someone else with push access tagging a commit, or moving an existing version tag: the tag rule
    refuses it, and only the Maintainer's approved tag on a merged commit reaches the credentials
    (AC-05).
  - An unsigned or mis-signed image published as a release: a tag never falls back, and the release
    check gates the draft (AC-04, AC-07).
  - The privacy policy outliving the code it describes: the gate ties the two (AC-08).
- **Security review verdict:** Required — a new credential boundary in a public repository.

## 7. Metrics / KPIs

- **Clean install** — baseline: no release exists; target: 3 of 3 clean-account installs from the
  first signed release open FocusBar with no "could not be checked" warning and no Open Anyway step
  (macOS's own one-time confirmation for an app downloaded from the Internet excepted), and show its
  icon.
- **Notarization** — baseline: never submitted; target: the first tag's app and disk image both
  accepted on their first submission.
- **Data kept on upgrade** — baseline: not measured; target: on the dogfood Mac, the history and
  settings made by the `make run` build are all there after installing the first signed release.
- **Publishing effort** — baseline: not measured; target: the Maintainer's first release needs no
  command beyond pushing the tag and publishing the draft, once the credentials are stored.

## 8. Open questions

- [ ] Will App Store Connect accept the name "FocusBar" and the bundle identifier `com.focusbar.app`?
  Default now: keep both — the bundle identifier cannot change after the first release without
  moving every Engineer's data (AC-11). — owner: Andrii R (Maintainer), due: before the first signed
  release
- [ ] Should `v1.0.0` go to the App Store as well as the direct download? Default now: direct download
  first; the listing is ready (AC-09). — owner: Andrii R (Maintainer), due: before `v1.0.0` is
  published
- [ ] Should the welcome, or FocusBar itself, warn when it runs from the disk image or Downloads,
  where open at login may not survive the next login? Default now: no; the disk image and the install
  guide say it (AC-10). Re-asked with the clean-account runs, which include opening from the image.
  — owner: Andrii R (default taken by the author under the standing instruction), due: after the
  first clean-account runs, before `v1.0.0` is published
- [ ] Does macOS ask before a Developer-ID-signed FocusBar opens the container an ad-hoc build
  created, does it keep the data, and does a refusal leave FocusBar on its store-could-not-open
  path? Default now: assumed to ask once and keep it, and a refusal assumed to take that path
  (AC-11); the install guide says so. — owner: Andrii R (Maintainer), due: the first signed build on
  the dogfood Mac
- [ ] The release runs the whole gate (AC-02), and two of the gate's reset-latency benchmarks fail on
  most runs of the repository's hosted runner (a debt carried from `app-chrome-settings`). With the
  gate as it is, most release runs would stop there. Default now: the release keeps the whole gate —
  no test is skipped or loosened for it; the Maintainer settles the budget or re-runs before the
  first tag. — owner: Andrii R (Maintainer), due: before the first version tag
