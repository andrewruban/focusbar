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

## Considered options

1. **A key in the preferences domain** — `FocusBarPreferenceKeys.globalShortcutsEnabled`, absent
   meaning on, listed in `all`; written on each change; after the reset's preferences step the
   shortcut controller re-reads it (now absent, so on) and claims the combinations.
2. **A row in the store**, written through the coordinator, with the switch defaulting to on when
   the store cannot be opened.

## Decision outcome

**Chosen:** Option 1. Option 2 cannot remember the switch in an unreachable-store launch (AC-12)
and would add a schema stage for one boolean; it would also make the shortcuts wait for the store
open at launch. Option 1 is the existing pattern, and the reset's existing re-seed step is where
the re-claim hooks in.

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
