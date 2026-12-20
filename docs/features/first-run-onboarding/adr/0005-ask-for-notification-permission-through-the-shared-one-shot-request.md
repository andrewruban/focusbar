---
status: Accepted
owner: "Andrii R"
reviewers: []
updated_at: "2026-12-20"
feature_size: "M"
ticket: "first-run-onboarding"
---

# 0005 — Ask for notification permission through the shared one-shot request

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

The spec fixes a button that asks macOS and a row that shows macOS's answer (AC-04). The options
are about who owns the request.

1. **`NotificationManager` owns it, with one shared one-shot** — it gains `permissionState()` (not
   asked, allowed, denied) and `requestPermissionFromWelcome()`, which sets the same
   `hasRequestedPermission` flag before awaiting, as `requestPermissionIfNeeded` does; a focus start
   later in the launch then does not ask again.
2. **A separate one-shot for the welcome** — the welcome's request leaves the flag alone, so the
   first focus start in the same launch calls the request again. macOS shows nothing the second time,
   but FocusBar would have asked twice in its own bookkeeping, and spec §6 counts requests.
3. **The welcome talks to the notification centre itself** — a second owner of the permission
   logic, beside the one session-flow AC-10 already tests.

## Decision outcome

**Chosen:** Option 1. One owner, one flag: session-flow AC-10's "never asks again by itself" keeps a
single implementation, and the welcome's request is the same request a focus start would make.

## Consequences

**Positive**
- No new preference, nothing for the reset to clear, nothing that can disagree with macOS.

**Negative**
- An Engineer who wants notifications off cannot say so in the welcome; they decline macOS's prompt
  or turn them off in System Settings, as today.

## Links

- Spec: [[../spec.md]] AC-04
- session-flow AC-10; `global-hotkeys` AC-13
