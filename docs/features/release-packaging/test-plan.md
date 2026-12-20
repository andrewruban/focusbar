---
status: Draft
owner: "Andrii R"
updated_at: "2026-12-20"
feature_size: "M"
---

# Test plan — release-packaging

> Spec: [spec.md](./spec.md) §5, §6 · Design: [sad.md](./sad.md) §5, §6, §8, §10 · Tasks:
> [tasks.json](./tasks.json). Levels chosen by the author under the owner's standing instruction
> (2026-12-17), not by the owner.

## Levels

- **unit**: shell functions and scripts run in isolation by the release suite
  (`scripts/release/tests/`), with stand-ins for the tools that would reach outside the machine. The
  tag form and version match, the build number, named steps, the notarize step (stand-in `xcrun`),
  the draft logic (stand-in `gh`), the temporary keychain (stand-in `security`) and the icon check.
- **integration**: the release scripts against the real macOS and Xcode tools on the test machine.
  That is one real ad-hoc Release build, a real disk image mounted read-only, the release check on
  it, and the same check on broken copies re-signed with the real `codesign`. The app-bundle
  structural tests read the real source tree, workflow and documents.
- **contract**: the release workflow file against the rules the credential boundary depends on
  (trigger, environment, main-line check, pins, no secret in a command). The runbook against the
  scripts and make targets it names.
- **component**: the built app's icon and `Info.plist` keys, read from the test host's own bundle
  and the asset catalog.
- **e2e-through-UI**: manual, by the Maintainer. Install from a signed release's disk image on a
  clean macOS account; open from Applications, from the image, and offline; upgrade over a `make run`
  build's data. The test host cannot sign with a Developer ID, reach Apple, or show Gatekeeper, so
  these are reported as unmeasured until run.
- **e2e**: the Maintainer's first version tag, through the release workflow to a draft release.
  Manual, unmeasured until run.

## Coverage

| AC | Test | Level | Task |
|---|---|---|---|
| AC-01 | the image mounts read-only and holds exactly FocusBar.app, an `Applications` link to `/Applications`, and the read-me whose name asks to drag FocusBar to Applications | integration | T3 |
| AC-01 | the release check refuses an image without the Applications link | integration | T4 |
| AC-01 | a signed release opens from Applications on a clean account with no could-not-be-checked warning, also offline, and shows its icon | e2e-through-UI | — (Maintainer) |
| AC-02 | release.sh runs build, check, notarize and staple the app, image, sign, notarize and staple it, stapled check, checksum and toolchain, in that order (stand-in `xcrun` records the calls) | unit | T6 |
| AC-02 | checksum and toolchain files are written only after the stapled check passes | unit | T6 |
| AC-02 | draft-release creates a draft with the image, checksum and toolchain when none exists | unit | T7 |
| AC-02 | draft-release replaces a draft an earlier run made for the tag | unit | T7 |
| AC-02 | draft-release stops, naming it, when the tag's release is published, and changes nothing | unit | T7 |
| AC-02 | the workflow's release job runs after the gate job, in the `release` environment, and calls release.sh then draft-release.sh | contract | T8 |
| AC-02 | the Maintainer's first tag produces a draft release | e2e | — (Maintainer) |
| AC-03 | a version tag of three whole numbers is accepted; `v1.0`, `v1.0.0-rc1`, `1.0.0` are refused | unit | T2 |
| AC-03 | a tag that differs from `MARKETING_VERSION` stops, naming both numbers and that the release PR must raise the version | unit | T2 |
| AC-03 | a `MARKETING_VERSION` that is not three whole numbers is refused | unit | T2 |
| AC-03 | release.sh stops before building on a mismatched tag | unit | T6 |
| AC-03 | the workflow triggers only on the three-number tag pattern | contract | T8 |
| AC-04 | a failing named step prints `stopped at: <step>` with its reason and exits non-zero | unit | T2 |
| AC-04 | no Developer ID identity → stopped at signing, nothing built kept | unit | T6 |
| AC-04 | missing notarization credentials → stopped at notarizing the app | unit | T6 |
| AC-04 | an Invalid notarization of the app → stopped at notarizing the app with Apple's issue summaries | unit | T6 |
| AC-04 | an Invalid notarization of the image → stopped at notarizing the disk image | unit | T6 |
| AC-04 | build-app.sh in release mode refuses to start without an identity — there is no ad-hoc fallback | unit | T3 |
| AC-05 | the workflow has no branch, pull-request, pull-request-target or dispatch trigger | contract | T8 |
| AC-05 | every `uses:` names a 40-hex commit | contract | T8 |
| AC-05 | every job runs `setup-toolchain.sh` before it builds; the script names Xcode 26.6 by path and XcodeGen 2.49.1 with its SHA-256 sum | contract | T8 |
| AC-05 | the credentialed job names the `release` environment; the gate job holds no secret | contract | T8 |
| AC-05 | the gate job checks the tagged commit is an ancestor of `origin/main`; checkout fetches full history | contract | T8 |
| AC-05 | no secret appears in a `run:` line; no script turns on shell tracing | contract | T8 |
| AC-05 | no credential value set in the environment appears in release.sh's output | unit | T6 |
| AC-05 | the temporary keychain is created, used and deleted, and the search list restored, without printing a secret | unit | T7 |
| AC-05 | the release environment, its reviewer and tag rule exist in the repository settings | e2e | — (Maintainer setup, unchecked until made) |
| AC-06 | `make test-build` makes an image named as a test build, runs the check in test mode, prints each check, the total time and the closing message | integration | T5 |
| AC-07 | the good test build passes every check | integration | T4 |
| AC-07 | an unsigned copy fails the signature check | integration | T4 |
| AC-07 | a copy re-signed with an extra entitlement fails the entitlements check, naming the key | integration | T4 |
| AC-07 | a copy re-signed with `get-task-allow` fails the entitlements check | integration | T4 |
| AC-07 | a copy re-signed without the sandbox fails the sandbox check | integration | T4 |
| AC-07 | a copy with another bundle identifier fails the bundle identifier check | integration | T4 |
| AC-07 | a copy with the wrong version fails the version check | integration | T4 |
| AC-07 | a copy with the wrong build number fails the build number check | integration | T4 |
| AC-07 | the ad-hoc test build checked in release mode fails the signature check | integration | T4 |
| AC-07 | the size check fails an image over the limit it is given | unit | T4 |
| AC-07 | the test build's signed entitlements are exactly the declared ones and the signature is ad hoc with the hardened runtime | integration | T3 |
| AC-07 | a signed release passes the check before notarization and in stapled mode | e2e | — (Maintainer's first tag) |
| AC-08 | the shipped sources hold no networking, analytics or logging call, and the packages no outside dependency | contract | T9 |
| AC-08 | a planted networking call, logging call or outside dependency fails the scan, naming the file, the call and the claim | unit | T9 |
| AC-08 | the privacy policy states the three claims and names the checks behind them | contract | T9 |
| AC-09 | the listing holds every field AC-09 names | contract | T11 |
| AC-09 | each listed feature is traced to an existing spec in a folder with a part report; a planted untraced feature fails | contract | T11 |
| AC-09 | every address is a main-line file address of an existing file; a planted missing file fails | contract | T11 |
| AC-09 | a planted placeholder token fails, naming it | unit | T11 |
| AC-10 | the image's read-me says open at login needs FocusBar in Applications | integration | T3 |
| AC-10 | the install guide has the open-at-login heading | contract | T10 |
| AC-10 | open at login turned on from the image, then FocusBar moved to Applications | e2e-through-UI | — (Maintainer, clean account) |
| AC-11 | the release check refuses a build with another bundle identifier | integration | T4 |
| AC-11 | the install guide has the heading on macOS's question about existing data | contract | T10 |
| AC-11 | a signed release finds the history made by a `make run` build on the dogfood Mac | e2e-through-UI | — (Maintainer) |
| AC-12 | `make-app-icon.swift --check` passes the committed PNGs and fails, naming the size, on one altered beyond the tolerance | unit | T1 |
| AC-12 | the built app names `AppIcon`; the catalog lists the ten sizes, each a PNG of its exact pixel size | component | T1 |
| AC-12 | the release check finds the ten `AppIcon` renditions in `Assets.car` and fails a copy without them | integration | T4 |
| AC-13 | every code-formatted repository path and make command in the runbook exists; a planted missing one fails | contract | T10 |
| AC-13 | the install guide has the four fixed headings; a missing one fails, naming it | contract | T10 |
| AC-14 | the build number equals the commit count of HEAD; a shallow clone is refused | unit | T2 |
| AC-14 | the test build's `CFBundleVersion` is that number | integration | T3 |

## Integration strategy

The release suite runs on the machine running the gate: the development Mac, or the hosted runner in
CI. It builds into a throwaway derived-data folder under `.build/release-suite/`. It mounts each image
read-only at a temporary mount point, detaches it, and deletes everything in a trap on exit, pass or
fail. Broken copies are made with `ditto` and re-signed ad hoc with `codesign` and an entitlements
file written for the case. The suite never touches the Maintainer's keychain or its search list,
never signs with a real identity, and never calls Apple or the release page host. Those tools are
reached through `XCRUN`, `GH` and `SECURITY` variables pointed at stand-ins in
`scripts/release/tests/stubs/`, which record their arguments and return canned output. The app-bundle
structural tests read the repository relative to `#filePath`, as `KeyPrivacyTests` does. Their
mutation cases feed the same parsing functions planted text, never edited files.

## Load / budgets

The spec's numeric NFRs are durations and a size, not throughput. Each one is printed where it is
measured:

- **Test build: ≤ 10 min** from `make test-build` to the checked image, clean build folder. Measured
  by the command's own timing on the development machine (T5) and reported as a developer-machine
  figure.
- **Release check: ≤ 60 s.** The check prints its own timing in the release suite (T4), the test
  build and the release workflow. Reported, not enforced.
- **Disk image: ≤ 25 MB.** The check prints the size and fails over it (T4).
- **Pull-request CI time added: ≤ 5 min per run.** Measured from the CI run's step timings on the
  shipping PR and compared with run 50636579606.
- **Tag to draft release: ≤ 45 min.** Unmeasured until the Maintainer's first tag.

## CI placement

The release suite and the app-bundle tests run in `make test`, so they run on every PR and on the CI
runner (`make -k test`). The e2e and e2e-through-UI rows are the Maintainer's. They are run on the
first tag and on clean macOS accounts before `v1.0.0` is published, and reported in the part
report's §8 as unmeasured until then.
