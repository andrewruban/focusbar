---
status: Accepted
owner: "Andrii R"
reviewers: []
updated_at: "2026-12-20"
feature_size: "M"
ticket: "first-run-onboarding"
---

# 0005 — One presenter shows the welcome and routes activations to it while open

- **Status:** Accepted
- **Date:** 2026-12-20
- **Deciders:** the SAD's author, under the owner's standing instruction of 2026-12-17 to take the
  recommended option. Not individually reviewed by the owner (Andrii R).

## Context

The welcome appears in three ways — at a first launch (ADR-0001), after a successful reset (spec
AC-10), and when the Engineer comes back to FocusBar while it is open (AC-08) — and an agent app's
window can fall behind other apps with no app-switcher entry to recover it. Today
`AppDelegate.respondToActivation` asks `ActivationResponse.showsSettingsWindow` whether a reopen or
switch-in should bring the settings window forward, and the reset's outcome alert is shown by
`LocalDataResetPrompt`.

## Decision drivers

- Spec AC-01, AC-08, AC-10; `app-chrome-settings` AC-06, AC-06b, AC-17.
- The launch wiring is skipped under the test harness, so anything decided in the delegate is
  untested unless it lives in a function the tests call.

## Considered options

1. **A `WelcomePresenter` built by the launch wiring and carried in `LaunchTail`**, with
   `offerAtLaunch()`, `showAfterReset()` and `isShowing`; `ActivationResponse` gains a target
   (`none`, `settings`, `welcome`) so "the welcome while it is open, else the settings window" is a
   table over the existing facts; `LocalDataResetPrompt` calls the presenter once a successful
   reset's alert is dismissed.
2. **A floating-level welcome window** that cannot fall behind — it would cover the Engineer's other
   apps and still not answer a reopen.
3. **Branches in `AppDelegate`** — untestable, as the delegate's launch block does not run in tests.

## Decision outcome

**Chosen:** Option 1. Each way the welcome appears is a call the tests can make, the routing is a
table test like `ActivationResponse` already has, and the delegate keeps one call per event.

## Consequences

**Positive**
- The welcome is reachable again by every route that reaches the settings window.

**Negative**
- `ActivationResponse` grows a third outcome; its table test grows with it.

## Links

- Spec: [[../spec.md]] AC-01, AC-08, AC-10
- `app-chrome-settings` ADR-0006 (runtime presentation and the activation rule)
