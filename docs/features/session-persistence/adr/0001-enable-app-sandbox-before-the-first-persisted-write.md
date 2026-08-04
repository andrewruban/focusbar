---
status: Accepted
owner: "Architect / Tech Lead"
reviewers: ["Tech Lead", "Security Lead"]
updated_at: "2026-08-04"
feature_size: "M"
ticket: "ROADMAP Month 2 — v0.2.0 persistence & restore (trust gate, N1)"
---

# 0001 — Enable App Sandbox before the first persisted write

- **Status:** Accepted
- **Date:** 2026-08-04
- **Deciders:** Architect / Tech Lead, with the developer during the design walk

## Context

`session-persistence` introduces the app's first on-disk personal data. Spec AC-08 states that the
data "lives only inside FocusBar's private sandbox container", and spec §6.1 names **process
isolation** as the single access control protecting it — with a mandatory security review.

A scan of the repository during this design pass found that **App Sandbox is not actually enabled**:
there is no `.entitlements` file anywhere in the tree, and `App/FocusBar/Info.plist` carries no
sandbox keys. The mechanism AC-08 depends on does not exist yet. Because the sandbox changes *where*
an app is allowed to write — a sandboxed app's support directory resolves inside
`~/Library/Containers/<bundle-id>/Data/…` rather than the user's plain `~/Library/Application
Support/…` — the decision cannot be deferred cheaply once real histories exist on disk.

## Decision drivers

- Spec **AC-08** requires container confinement as the access boundary; without the sandbox the AC is unimplementable as written.
- Spec **§6.1** classifies the data confidential and marks the security review **Required** — this is the feature that creates the boundary being reviewed.
- Spec **§2 / N1** — "no session is ever silently lost". A later path change is a data migration, and a botched migration is exactly the silent loss the whole month exists to prevent.
- **`ROADMAP.md` Month 6** already requires App Sandbox for Mac App Store submission — the work is committed regardless; only its timing is in question.
- **Cost is minimal now and grows monotonically**: today zero users have stored history, so enabling the sandbox migrates nothing.

## Considered options

1. **Enable App Sandbox now, before any persistence code ships** — add `FocusBar.entitlements` with `com.apple.security.app-sandbox` and wire it through `project.yml`, so the store is born inside the container.
2. **Defer to Month 6 (launch) and soften AC-08** — persist to the ordinary application-support directory this month, accept a path migration at launch, and weaken the spec's access-boundary claim again.

## Decision outcome

**Chosen: Option 1 — enable the sandbox now.** It is the only option under which AC-08 is true at the
moment it ships rather than a promise. It also removes a data migration from Month 6, which is
already the heaviest month (onboarding, hotkeys, notarization, App Store submission) and the worst
possible place to move a user's only copy of their work history. The work is committed by the roadmap
either way; doing it before the first write makes it free.

## Consequences

**Positive**
- AC-08 and §6.1 describe the real mechanism at ship time — the mandatory security review has something honest to review.
- No path migration ever needs to run: the store's first and only home is the container.
- Month 6's launch scope shrinks by one risky data-moving task.

**Negative**
- Adds sandbox setup to a month otherwise scoped purely to durability, including the possibility that the sandbox surfaces an unrelated entitlement need in the current app.
- Any future capability that reaches outside the container (CSV export in Month 9, global hotkeys in Month 6) must now be designed sandbox-safe from the start rather than discovered late.

**Neutral**
- CI builds with `CODE_SIGNING_ALLOWED: NO` (`project.yml`), so entitlements are not activated in the CI build. Real container confinement must therefore be verified by a locally signed build, not by the CI job — the verification step in §10 says so explicitly.
- The container is still readable by a non-sandboxed process running as the same user, and is still captured by Time Machine. Those limits are accepted and stated in spec AC-08; this ADR does not claim to close them.

## Links

- Spec: [[../spec.md]] — AC-08, §6.1
- SAD: [[../sad.md]] §2
- Related: `docs/adr/0003-persistence-swiftdata.md` (the project-wide persistence + migration convention)
