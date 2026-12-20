---
status: Accepted
owner: "Andrii R"
reviewers: []
updated_at: "2026-12-20"
feature_size: "M"
ticket: "release-packaging"
---

# 0005 — Release only from an approved version-tag run in a protected environment, with pinned steps

- **Status:** Accepted
- **Date:** 2026-12-20
- **Deciders:** the SAD's author, under the owner's standing instruction of 2026-12-17 to take the
  recommended option. Not individually reviewed by the owner (Andrii R).

## Context

The repository is public. A workflow file pushed to any branch runs with the repository's plain
secrets, so release credentials kept as plain secrets would be readable by anyone with push access,
and by a workflow changed on a branch (spec AC-05, CONTEXT). A third-party action referenced by a
movable tag can change under the workflow. The release must run only for the Maintainer's version
tag on a commit merged into the main line, and must stop on a wrong version before building (AC-03).

## Decision drivers

- Spec AC-03, AC-05, §6.1 abuse cases; NFR "credentials exposed: 0".
- What the gate can check (the workflow file) versus what only the Maintainer can set (repository
  settings).

## Considered options

The spec fixes the outer shape. The credentials live in a release environment that releases them only
to an approved version-tag run, never as plain repository secrets (AC-05, CONTEXT "Release
credentials"). A release starts from a version tag, not from a manual dispatch (AC-02). The choices
left are where the main-line and version checks run, and how the outside steps are pinned.

1. **A separate credential-free gate job, then the environment job, with every job pinning its
   toolchain through one script.**
   - The workflow triggers only on `push` of tags matching `v[0-9]+.[0-9]+.[0-9]+`; it has no
     `pull_request`, `pull_request_target`, `workflow_dispatch` or branch trigger.
   - A credential-free `gate` job checks that the tagged commit is an ancestor of `origin/main`,
     that the tag matches the version, and runs `make vet && make test`.
   - Only then does a `release` job start in the protected `release` environment. The environment
     admits only tags matching `v*.*.*`; its deployment rules use glob syntax, where `+` is literal,
     so exactness comes from the trigger and from `lib.sh`. It needs the Maintainer's approval and
     holds the secrets.
   - A repository tag rule lets only the Maintainer create, move or delete `v*` tags, so nobody
     else can repoint an existing version tag.
   - Both jobs run `scripts/release/setup-toolchain.sh` before anything builds. It selects Xcode by
     exact path through `DEVELOPER_DIR` and downloads XcodeGen 2.49.1, checked against its SHA-256
     sum. The app the release job ships is therefore built with the toolchain the gate job tested.
     Every `uses:` names a 40-hex commit.
   - Permissions default to `contents: read`; the `release` job alone gets `contents: write`.
2. **The checks inside the environment job, before the steps that use the secrets.** It is one job
   fewer. But the approval would be asked before the gate's result is known, and the secrets would be
   in the job's environment while the gate's test code runs.
3. **Pins through package-manager formulas and a third-party Xcode-selection action.** A formula
   resolves to whatever version is current, and an action adds a third-party step to the credentialed
   job.

## Decision outcome

**Chosen:** Option 1. The secrets exist only inside the `release` environment. They reach a job only
on a version-tag ref, and only after the Maintainer has approved a run whose gate job already passed
on a main-line commit, and the gate never runs while the secrets are present. `ReleaseWorkflowTests`
checks every rule that lives in the file, per job. The runbook
lists the environment, the reviewer, the tag pattern and the tag rule as the Maintainer's one-time
setup; they are reported unchecked until made.

## Consequences

**Positive**
- A pull request, a fork, a branch workflow or someone else's tag gets no credential: the
  environment refuses the ref, or waits for an approval that never comes.
- A movable third-party reference turns the gate red.

**Negative**
- The Maintainer clicks "approve" once per release; that is the point, but it adds a step.
- When the pinned Xcode leaves the runner image, the gate job fails until the pin is bumped.
- Repository settings cannot be proven from the source; a missing environment rule is caught only
  by the runbook's setup list.

## Links

- Spec: [[../spec.md]] AC-03, AC-05, §6.1; CONTEXT "Release credentials", "Version tag"
- `.github/workflows/ci.yml` — holds no secret; its checkout fetches the full history, which the release suite's build number needs (sad.md §7)
