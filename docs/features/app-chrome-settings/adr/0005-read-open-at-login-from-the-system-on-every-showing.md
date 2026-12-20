---
status: Accepted
owner: "Andrii R"
reviewers: []
updated_at: "2026-12-19"
feature_size: "M"
ticket: "app-chrome-settings"
---

# 0005 — Read open at login from the system on every showing of the settings window, through a LoginItemControlling port

- **Status:** Accepted
- **Date:** 2026-12-19
- **Deciders:** the SAD's author, under the owner's standing instruction of 2026-12-17 to take the
  recommended option. Not individually reviewed by the owner (Andrii R).

## Context

Whether macOS opens FocusBar at login is held by macOS. The Engineer can change it in System
Settings without opening FocusBar, macOS can hold a registration until the Engineer approves it,
and a registration can be lost when the app is moved or replaced. The system service reports four
states for the main app — enabled, requires approval, not registered, not found — and can refuse a
change with an error. The test host has no real login item and must not register one.

## Decision drivers

- Spec AC-01 to AC-04 and §6 "0 mismatches over every state the system can report, on every
  showing of the window".
- Spec CONTEXT "Showing the settings window": opening it, bringing it forward from anywhere, and
  returning to FocusBar from another app while it is open.
- Spec §6: opening the popover makes 0 login-service queries.
- §2 convention: a system service sits behind an app-layer protocol with a test double.

## Considered options

The spec already rules out showing a remembered choice (CONTEXT, "Open at login"); the live
question is when the system is asked.

1. **Ask on every showing.** A `LoginItemControlling` protocol — read the state, register,
   unregister, open the Login Items pane — with the system adapter in production and a double in
   tests. The model refreshes from `SettingsWindowController.onWillShow` and when the app becomes
   active while the window is visible; enabled maps to on, requires approval to approval needed,
   and every other report to off (spec AC-04).
2. **Ask on a timer while the window is visible** — every few seconds, so a change made in System
   Settings appears without returning to FocusBar.

## Decision outcome

**Chosen:** Option 1. The Engineer can change the setting elsewhere only by leaving FocusBar for
System Settings, and coming back is itself a showing, so option 2's timer buys nothing the showing
hooks do not, and costs a wake-up every few seconds for as long as the window is open, against
N2's "without waking the app unnecessarily".

## Consequences

**Positive**
- The window can never show a stale state for longer than it stays in the background.
- The double makes every system state and every refusal testable without touching the real
  login items.

**Negative**
- A window left in front while the Engineer changes the setting elsewhere without leaving FocusBar
  (not possible in practice: System Settings is another app) would not refresh until shown again.
- The production adapter itself — the four-way mapping from the system's report — is covered by one
  thin test of the mapping, not by a real registration; a real registration is a manual check (§11).

**Neutral**
- AC-16's "still set to open at login" after a reset is the same read, done once after the
  unregister attempt.

## Links

- Spec: [[../spec.md]] AC-01 to AC-04, AC-16; §6
- SAD: [[../sad.md]] §5, §6 (flow 2)
- Related ADR: [[0003-reset-in-a-fixed-order-behind-a-session-start-latch]]
