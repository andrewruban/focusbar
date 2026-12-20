---
status: Accepted
owner: "Andrii R"
reviewers: []
updated_at: "2026-12-20"
feature_size: "M"
ticket: "first-run-onboarding"
---

# 0006 — Ask for notification permission through the one-shot request, from a button

- **Status:** Accepted
- **Date:** 2026-12-20
- **Deciders:** the SAD's author, under the owner's standing instruction of 2026-12-17 to take the
  recommended option. Not individually reviewed by the owner (Andrii R).

## Context

R22 lists a notifications toggle. FocusBar has no notifications setting: macOS's permission decides
(session-flow AC-10), requested once per launch at the first focus started by a route other than a
global shortcut (`NotificationManager.requestPermissionIfNeeded`, `global-hotkeys` AC-13), and macOS
shows its prompt only until it has been answered.

## Decision drivers

- Spec AC-04: the welcome asks macOS only when the Engineer chooses the button; the row shows
  macOS's answer; FocusBar never asks again by itself.
- Apple HIG: ask in context; App Review: no placeholder controls.

## Considered options

1. **A button that spends the same one-shot request** — `NotificationManager` gains
   `permissionState()` (not asked, allowed, denied) and a request entry for the welcome that sets
   the same `hasRequestedPermission` flag before awaiting, so a later focus start does not ask again
   in this launch.
2. **A switch stored as a preference** — "off" would only hold back the prompt while macOS might
   allow notifications; "on" would claim what macOS may refuse.
3. **Ask when the welcome opens** — a prompt the Engineer did not ask for, against the HIG.

## Decision outcome

**Chosen:** Option 1. The welcome shows only what macOS reports, and the request is the existing
one, so session-flow AC-10's "never asks again by itself" keeps one owner.

## Consequences

**Positive**
- No new preference, nothing for the reset to clear, nothing that can disagree with macOS.

**Negative**
- An Engineer who wants notifications off cannot say so in the welcome; they decline macOS's prompt
  or turn them off in System Settings, as today.

## Links

- Spec: [[../spec.md]] AC-04
- session-flow AC-10; `global-hotkeys` AC-13
