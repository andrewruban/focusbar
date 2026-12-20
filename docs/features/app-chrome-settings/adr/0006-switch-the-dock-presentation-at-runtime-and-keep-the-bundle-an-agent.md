---
status: Accepted
owner: "Andrii R"
reviewers: []
updated_at: "2026-12-19"
feature_size: "M"
ticket: "app-chrome-settings"
---

# 0006 — Switch the Dock presentation at runtime from the stored preference and keep the bundle a menu-bar agent

- **Status:** Accepted
- **Date:** 2026-12-19
- **Deciders:** the SAD's author, under the owner's standing instruction of 2026-12-17 to take the
  recommended option. Not individually reviewed by the owner (Andrii R).

## Context

FocusBar is a menu-bar agent twice over: `Info.plist` declares it, and `AppDelegate.main()` sets
`AppConfiguration.activationPolicy` (`.accessory`) before the run loop. A Dock icon needs the regular
policy. With the icon shown, macOS sends the app a reopen when the Dock icon is clicked or the app is
opened again from Finder; switching to it with the app switcher only activates it, with no reopen.
The spec wants a reopen and a switch-in with no window open to bring the settings window forward
(AC-06, AC-17), and starting FocusBar never to open a window or take focus (AC-06b).

## Decision drivers

- Spec AC-05: shown or hidden within one second, the settings window staying open and in front.
- Spec AC-06, AC-06b, AC-17; US-05 — a way in that does not depend on the menu-bar item.
- Spec §6: the switch is applied before control returns from the choice, testable in the suite.
- ADR-0001: the preference is readable synchronously at `main()`.

## Considered options

1. **Keep the bundle an agent and switch the policy at runtime**: `main()` applies the regular or
   the accessory policy from the stored preference before the run loop; a change applies at once
   and re-activates the settings window so it stays in front. Reopen shows the settings window in
   both presentations. A switch-in shows it only when no FocusBar window is visible, the launch has
   finished, and the activation did not come from the Engineer's own click on the menu-bar item.
2. **Make the bundle a regular app and switch to the agent policy at launch** when the icon is off —
   which shows a Dock icon for an instant on every launch of the default configuration.
3. **Apply the change only at the next launch.**

## Decision outcome

**Chosen:** Option 1. Option 2 makes the default configuration flash a Dock icon at every launch,
including at login; option 3 contradicts AC-05's one second. Keeping the bundle declaration means a
launch with the default preference behaves exactly as today.

## Consequences

**Positive**
- The default configuration is byte-for-byte today's launch.
- The settings window is reachable from the Dock, from Finder, Launchpad or Spotlight, and from
  the app switcher.

**Negative**
- With the icon shown, clicking the menu-bar item also activates the app. The switch-in rule must
  tell that activation apart from a switch-in, or every popover open would also open the settings
  window. The menu-bar controller marks its own click before the popover shows; a test drives both.
- The settings window exists only after launch wiring completes (`AppComposition.LaunchTail`); a
  reopen in the first instants of a launch has nothing to show and is ignored (§11).
- The test host cannot show the Dock: the suite proves the policy switch, the Dock itself is a
  manual check (spec §6).

**Neutral**
- Changing the policy does not change the main menu (`AppComposition.makeAppMenu`); with the icon
  shown, the existing FocusBar menu becomes visible when the app is active.

## Links

- Spec: [[../spec.md]] AC-05, AC-06, AC-06b, AC-17; §6
- SAD: [[../sad.md]] §8
- Related ADR: [[0001-keep-presentation-preferences-in-the-preferences-domain]]
