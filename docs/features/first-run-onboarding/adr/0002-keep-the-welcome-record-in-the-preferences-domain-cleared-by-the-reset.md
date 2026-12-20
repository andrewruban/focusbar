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

"Welcome finished" (CONTEXT) must survive relaunches, be removed by a reset (it is local data, spec
AC-10), and be kept even when the rhythm cannot be saved (spec AC-07). The spec rules out the store
for it (AC-07: "the record does not depend on the stored data"). FocusBar's preferences domain holds
the app-chrome preferences and the shortcuts switch, and the reset clears exactly the keys listed in
`FocusBarPreferenceKeys.all`.

## Decision drivers

- Spec AC-06, AC-07, AC-10.
- `app-chrome-settings` §6 "Reset completeness": 0 FocusBar preferences carried over.

## Considered options

1. **A Boolean key, listed in `FocusBarPreferenceKeys.all`**, read and written through
   `AppChromePreferenceStoring.welcomeFinished`.
2. **The version of the welcome last finished** (an integer, absent meaning none) — would let a later
   release show a revised welcome to Engineers who finished an older one, at the cost of a comparison
   the spec does not ask for.
3. **A Boolean key outside the reset's list**, kept across a reset — the welcome would then not come
   back after a reset, which spec AC-10 requires; listed only to record why the key is in the list.

## Decision outcome

**Chosen:** Option 1. The spec says "never shown again"; a revised welcome is a future decision, and a
Boolean migrates to Option 2 later by reading `true` as version 1. Being in the list, the reset clears
it with no new code, and the completeness test that enumerates the list covers it.

## Consequences

**Positive**
- No migration; the reset covers it structurally.

**Negative**
- The record and the store can disagree after a store loss (record present, history gone): the
  welcome then stays away, which is the safer error.

## Links

- Spec: [[../spec.md]] AC-06, AC-07, AC-10
- `app-chrome-settings` ADR-0001; `global-hotkeys` ADR-0005
