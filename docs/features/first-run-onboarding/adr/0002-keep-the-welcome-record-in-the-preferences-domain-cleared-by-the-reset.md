---
status: Accepted
owner: "Andrii R"
reviewers: []
updated_at: "2026-12-20"
feature_size: "M"
ticket: "first-run-onboarding"
---

# 0002 — Keep the welcome record in the preferences domain, cleared by the reset

- **Status:** Accepted
- **Date:** 2026-12-20
- **Deciders:** the SAD's author, under the owner's standing instruction of 2026-12-17 to take the
  recommended option. Not individually reviewed by the owner (Andrii R).

## Context

"Welcome finished" (CONTEXT) must survive relaunches, be removed by a reset (it is local data), and
be written even when the rhythm cannot be saved (spec AC-07). FocusBar keeps two kinds of local
data: the SwiftData store, behind the coordinator, and the preferences domain, where the app-chrome
preferences and the shortcuts switch live and which the reset clears through
`FocusBarPreferenceKeys.all`.

## Decision drivers

- Spec AC-07: the record does not depend on the stored data.
- Spec AC-10 and `app-chrome-settings` AC-09: a reset removes it, so the welcome comes back.
- No schema stage for one Boolean.

## Considered options

1. **One key in the preferences domain**, added to `FocusBarPreferenceKeys.all`, read and written
   through `AppChromePreferenceStoring`.
2. **A new kind in the store** (a `SchemaV5` stage) — a migration for one Boolean, and a record
   that fails with the store, so AC-07's "kept even though the rhythm is not" would not hold.

## Decision outcome

**Chosen:** Option 1. The reset clears it with no new code path, the completeness test that
enumerates `FocusBarPreferenceKeys.all` covers it, and it is written whatever the store does.

## Consequences

**Positive**
- No migration; the reset covers it structurally.

**Negative**
- The record and the store can disagree after a store loss (record present, history gone): the
  welcome then stays away, which is the safer error.

## Links

- Spec: [[../spec.md]] AC-06, AC-07, AC-10
- `app-chrome-settings` ADR-0001; `global-hotkeys` ADR-0005
