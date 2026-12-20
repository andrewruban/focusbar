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

The form is fixed by spec AC-09: each address is a file address on the public repository's main
line, so a Pages site or a separate website is excluded. The choice left is where the files live,
since the paths become published addresses.

1. **`PRIVACY.md` and `SUPPORT.md` at the repository root.** The addresses are short, and GitHub
   shows `SUPPORT.md` to anyone opening an issue.
2. **Under `docs/`** (for example `docs/legal/privacy-policy.md`). They sit with the other documents,
   but the addresses are longer, the support page loses GitHub's issue-form link, and a future
   reorganisation of `docs/` would break published addresses.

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
