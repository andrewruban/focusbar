---
status: Accepted
owner: "Andrii R"
reviewers: []
updated_at: "2026-12-20"
feature_size: "M"
ticket: "first-run-onboarding"
---

# 0004 — Report a choice that did not take effect by opening the settings window

- **Status:** Accepted
- **Date:** 2026-12-20
- **Deciders:** the SAD's author, under the owner's standing instruction of 2026-12-17 to take the
  recommended option. Not individually reviewed by the owner (Andrii R).

## Context

Two choices can fail to take effect on Start: open at login (macOS needs approval or refuses —
spec AC-05) and the rhythm (the store refuses the write — AC-07). Both failures already have a home
in the settings window: its open-at-login row shows the state macOS reports with the approval hint
or the refusal message (`app-chrome-settings` AC-02, AC-03), and its notice area shows "Your rhythm
couldn't be saved." from the coordinator's `.settingsWriteFailure` (`settings-presets` AC-10).

## Decision drivers

- Spec AC-05, AC-07: never present a choice as made when it was not; say why in plain language.
- One way to report each failure, not two that can drift.

## Considered options

1. **Close the welcome and open the settings window**, which carries both messages where those
   settings are shown.
2. **Keep the welcome open on a result state** — a second rendering of the approval hint, the
   refusal message and the save notice, each needing its own tests and copy.
3. **An alert** — modal, says what failed but cannot show the state now in effect or offer the
   System Settings link the settings window already has.

## Decision outcome

**Chosen:** Option 1. It reuses the one surface that already shows each state and its fix, and the
welcome stays a one-page window with no result mode.

## Consequences

**Positive**
- No new copy for the failures; the settings window's tests already cover their wording.

**Negative**
- The Engineer moves from one window to another on a failure; accepted, as failures are rare and
  the settings window is where the fix lives.

## Links

- Spec: [[../spec.md]] AC-05, AC-07
- `app-chrome-settings` AC-02, AC-03; `settings-presets` AC-10
