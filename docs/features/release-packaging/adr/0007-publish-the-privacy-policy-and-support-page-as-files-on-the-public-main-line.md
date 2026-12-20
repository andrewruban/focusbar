---
status: Accepted
owner: "Andrii R"
reviewers: []
updated_at: "2026-12-20"
feature_size: "M"
ticket: "release-packaging"
---

# 0007 — Publish the privacy policy and support page as files on the public main line

- **Status:** Accepted
- **Date:** 2026-12-20
- **Deciders:** the SAD's author, under the owner's standing instruction of 2026-12-17 to take the
  recommended option. Not individually reviewed by the owner (Andrii R).

## Context

App Store Connect requires a privacy policy address, and the listing names a support address
(spec AC-09, US-05). Once the addresses are entered into App Store Connect and printed in older
listings, changing them breaks links, so the choice is hard to reverse. The gate must be able to
check that each address's page exists (AC-09). The repository is public.

## Decision drivers

- Spec AC-09 ("a file address on the public repository's main line"), US-05, §3 (no server).

## Considered options

1. **`PRIVACY.md` and `SUPPORT.md` at the repository root**, linked by their file addresses on the
   public main line. The gate maps each address to its path. GitHub also shows `SUPPORT.md` to
   anyone opening an issue.
2. **A GitHub Pages site.** The address is nicer, but the site must be switched on and built by the
   Maintainer, and a page's existence depends on a build the gate cannot see.
3. **Pages on a separate website.** That needs hosting, a domain and upkeep the project does not
   have, and is outside the repository the gate checks.

## Decision outcome

**Chosen:** Option 1. The addresses resolve as soon as the release PR is merged into `main`, and each
is a file the gate can find. The support page sends the Engineer to the public repository's issues,
with no personal e-mail address.

## Consequences

**Positive**
- No extra hosting; the policy lives next to the code whose claims it states (AC-08).

**Negative**
- The pages render as GitHub file views, not branded pages.
- They exist at their addresses only once merged into `main`. Until then the listing's addresses
  point at files that are on the release branches only; the runbook's App Store steps come after the
  merge.

## Links

- Spec: [[../spec.md]] AC-08, AC-09, US-05
