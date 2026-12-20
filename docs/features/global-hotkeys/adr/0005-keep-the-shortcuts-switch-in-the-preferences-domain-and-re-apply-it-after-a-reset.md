---
status: Accepted
owner: "Andrii R"
reviewers: []
updated_at: "2026-12-20"
feature_size: "M"
ticket: "global-hotkeys"
---

# 0005 — Keep the shortcuts switch in the preferences domain and re-apply it after a reset

- **Status:** Accepted
- **Date:** 2026-12-20
- **Deciders:** the SAD's author, under the owner's standing instruction of 2026-12-17 to take the
  recommended option. Not individually reviewed by the owner (Andrii R).

## Context

The switch must be read at launch — including a launch whose stored history cannot be opened, in
which it must still work and be remembered (spec AC-12) — and a reset must return it to on and take
the combinations again without a relaunch (AC-11). `app-chrome-settings` ADR-0001 keeps the Dock
icon and menu-bar format in `UserDefaults.standard` for the same reasons; ADR-0004 of that feature
re-seeds the first-launch state in place after `clearFocusBarPreferences()`.

## Decision drivers

- Spec AC-12: remembered in an unreachable-store launch, like the Dock icon and the format.
- Spec AC-11: a reset turns the shortcuts back on and re-claims them, without a relaunch.
- `LocalDataResetCompletenessTests` checks every key in `FocusBarPreferenceKeys.all`.

Where the switch is kept is forced by spec AC-12 — outside the stored history, in the preferences
domain, as `FocusBarPreferenceKeys.globalShortcutsEnabled` (absent meaning on, listed in `all`) —
so the options are about how a reset's clearing of that key reaches the claimed combinations.

## Considered options

1. **The reset's re-seed step tells the shortcut controller** — after the preferences step, and only
   when the data was removed, `LocalDataReset` calls the controller's re-apply, which re-reads the
   key (now absent, so on), claims the combinations and updates the settings model.
2. **The shortcut controller observes the preferences domain** for changes to its key and re-applies
   whenever the value changes, whoever changed it.

## Decision outcome

**Chosen:** Option 1. It runs at a known point in the reset's fixed order (`app-chrome-settings`
ADR-0003) — after the data is gone and only then — and a failed reset never reaches it. Option 2
ties the controller to change notifications of a shared defaults domain that every other
preference writes to, and its re-apply would run at whatever moment the notification arrives
rather than at a fixed step; the existing re-seed step already re-applies the Dock icon and format
the same explicit way.

## Consequences

**Positive**
- Readable before the store opens, independent of it; no schema change.
- Covered by the existing reset completeness check once the key is in `all`.

**Negative**
- The reset sequence gains one more re-seed call, which must run after the preferences are cleared
  and only when the reset removed the data (a failed reset leaves the switch as it was).

**Neutral**
- Like the other app-chrome preferences, the write bypasses the coordinator by design (it is not
  store access).

## Links

- Spec: [[../spec.md]] AC-06, AC-11, AC-12
- SAD: [[../sad.md]] §4, §8
- Related ADR: `app-chrome-settings` ADR-0001, ADR-0004
