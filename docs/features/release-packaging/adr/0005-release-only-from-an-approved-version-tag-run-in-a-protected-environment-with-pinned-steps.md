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

1. **Three layers.**
   - The workflow triggers only on `push` of tags matching `v[0-9]+.[0-9]+.[0-9]+`; it has no
     `pull_request`, `pull_request_target`, `workflow_dispatch` or branch trigger.
   - A credential-free `gate` job checks that the tagged commit is an ancestor of `origin/main`,
     that the tag matches the version, and runs `make vet && make test` with Xcode and XcodeGen
     pinned.
   - Only then does a `release` job start in the protected `release` environment. That environment
     admits only tags matching the version pattern, needs the Maintainer's approval, and holds the
     secrets.
   - A repository tag rule lets only the Maintainer create `v*` tags.
   - Every `uses:` names a 40-hex commit; XcodeGen is downloaded at an exact version and checked
     against a SHA-256 sum; Xcode is selected by exact path.
   - Permissions default to `contents: read`; the `release` job alone gets `contents: write`.
2. **Plain repository secrets, with the workflow checking the actor and the branch itself.** A
   workflow changed on any branch would get the secrets before its own checks ran, which AC-05
   rules out.
3. **A manually dispatched release** (`workflow_dispatch` with a version input). It can run on any
   branch the dispatcher picks, and the version would come from an input, not a tag.

## Decision outcome

**Chosen:** Option 1. The secrets exist only inside the `release` environment. They reach a job only
on a version-tag ref, and only after the Maintainer has approved a run whose gate job already passed
on a main-line commit. `ReleaseWorkflowTests` checks every rule that lives in the file. The runbook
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
- `.github/workflows/ci.yml` (unchanged; it holds no secret)
