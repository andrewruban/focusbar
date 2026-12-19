---
status: Accepted
owner: "Andrii R"
reviewers: []
updated_at: "2026-12-19"
feature_size: "M"
ticket: "app-chrome-settings"
---

# 0001 — Keep the Dock-icon and menu-bar-format preferences in the app's preferences domain, not the store

- **Status:** Accepted
- **Date:** 2026-12-19
- **Deciders:** the SAD's author, under the owner's standing instruction of 2026-12-17 to take the
  recommended option. Not individually reviewed by the owner (Andrii R).

## Context

The feature adds two preferences FocusBar owns — whether the Dock icon is shown, and which
menu-bar title format is used (spec AC-05, AC-07). Both decide how the app looks from the first
instant: the presentation is set in `AppDelegate.main()` before the run loop starts, and the
status item is drawn by `AppComposition.makeMenuBar` before the store is even resolved. The store
opens asynchronously and may take up to `AppComposition.storeOpenTimeout` (ten seconds) before the
launch falls back to an in-memory store that saves nothing. Every other user preference so far is a
fixed-id row in the store, written through `SessionPersistenceCoordinator`
(`StoredNotificationSoundPreference`, `StoredWorklogPreference`); the note-prompt boundary pair is
the one precedent for the preferences domain.

## Decision drivers

- Spec AC-05 / AC-07: a choice takes effect within one second and survives a relaunch.
- Spec AC-06b: starting FocusBar with the Dock icon on shows the icon and nothing else — so the
  presentation must be known before the first window or activation, not ten seconds later.
- Spec AC-14 and CONTEXT "Stored data not reachable this launch": a launch without the store must
  still present the app as the Engineer chose.
- `CLAUDE.md`: every store write goes through the coordinator, which counts failures.

## Considered options

1. **The preferences domain** (`UserDefaults.standard`), behind a small app-layer protocol, read
   synchronously at `main()` and when the menu bar is built, written on each change.
2. **A `SchemaV5` fixed-id row written through the coordinator**, plus a pre-store cache of the
   same two values in the preferences domain so launch can read them before the store opens.
3. **A `SchemaV5` row alone**, launching as an agent with the default format and switching once the
   store has loaded.

## Decision outcome

**Chosen:** Option 1. It is the only option that meets AC-06b and the unreachable-store case
without a second copy: option 2 keeps the same two values in two places that a failed store write
can make disagree, and option 3 shows the wrong Dock state and format for up to ten seconds and,
in an unreachable-store launch, for the whole launch.

## Consequences

**Positive**
- The presentation is correct from the first frame, in every launch, with or without the store.
- No schema stage: the feature ships without a migration of the Engineer's real store.

**Negative**
- These writes are not counted by the coordinator's failure counters. Writes to the preferences
  domain do not report failure, so there is nothing to count; the trade is stated here rather than
  hidden.
- Local data now lives in two places, which is what makes reset atomicity a sequencing problem
  (ADR-0003) rather than one transaction.

**Neutral**
- Moving the two values into the store later is a one-time copy at launch.

## Links

- Spec: [[../spec.md]] AC-05, AC-06b, AC-07, AC-14
- SAD: [[../sad.md]] §4 (choice 1)
- Related ADR: [[0003-reset-in-a-fixed-order-behind-a-session-start-latch]]
