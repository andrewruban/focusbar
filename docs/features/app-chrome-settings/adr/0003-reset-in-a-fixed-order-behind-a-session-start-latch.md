---
status: Accepted
owner: "Andrii R"
reviewers: []
updated_at: "2026-12-19"
feature_size: "M"
ticket: "app-chrome-settings"
---

# 0003 — Reset in a fixed order — store, preferences, login item — behind a session-start latch held from confirmation to completion

- **Status:** Accepted
- **Date:** 2026-12-19
- **Deciders:** the SAD's author, under the owner's standing instruction of 2026-12-17 to take the
  recommended option. Not individually reviewed by the owner (Andrii R).

## Context

Local data lives in two places — the store and the preferences domain (ADR-0001) — and open at
login lives in macOS. The confirmation is open for as long as the Engineer likes, and during it the
engine can move on: a running break can end, a notification action or a global hotkey (a later
slice) can start a focus. Every state change is written to the store by the coordinator's observer
(`SessionPersistenceCoordinator.attach(to:)`), so even returning to idle writes a live snapshot.
After the reset the store must hold nothing (spec §6).

## Decision drivers

- Spec AC-11 / AC-12: refused during a session in progress, judged at the moment of confirming; no
  session can start until the reset has finished.
- Spec AC-13: a failure leaves every session, note and setting — and open at login — as it was.
- Spec AC-14: refused before confirmation when the store is not durable this launch.
- Spec AC-16: macOS refusing to turn open at login off does not undo the reset.
- Spec §6 "Reset completeness": 0 records afterwards.

## Considered options

1. **Fixed order with a latch.** On confirm, on the main actor and before any `await`: refuse if
   a session is in progress or the store is not durable; otherwise set a latch that makes
   `SessionController` refuse every command that starts a segment, and makes the coordinator
   suppress the writes of state changes. Then drain in-flight writes and remove the store's contents
   in one transaction (ADR-0002) — on failure, release the latch and stop. On success, clear the
   preferences, re-seed the live models (ADR-0004), return the engine to idle with its write
   suppressed, release the latch, and only then turn open at login off.
2. **Same order without a latch**, relying on the refusal at confirmation.
3. **Preferences and login item first, store last.**

## Decision outcome

**Chosen:** Option 1. Without the latch, option 2 lets a focus start while the removal awaits the
store, and its snapshot lands after the deletion. Option 3 changes things that cannot be restored
before the one step that can fail. Ordering the store first puts the only failing step ahead of
everything else; writes to the preferences domain do not fail; and the login item, the one step
macOS may refuse, comes last, where refusing it cannot reach back into the data (AC-16).

## Consequences

**Positive**
- AC-13 holds by construction: the store transaction is the first change.
- The store is empty at the end: the return to idle is applied with its write suppressed, so a fresh
  install and a reset look the same on disk.

**Negative**
- Resting between segments is cleared only after the store succeeds, so a failed reset from rest
  leaves the Engineer resting, as AC-13 asks — but the latch must be released on every exit path,
  including a thrown error, or the timer can never start again. The latch is released by `defer`,
  and a test drives the failure path.
- Suppressing writes during the reset is a second mode in the coordinator's observer; it is scoped
  to the latch and tested both ways.

**Neutral**
- The latch also covers the global hotkeys of a later Month 6 slice, since every start goes through
  `SessionController`.

## Links

- Spec: [[../spec.md]] AC-11 to AC-16
- SAD: [[../sad.md]] §4 (choice 3), §6
- Related ADR: [[0001-keep-presentation-preferences-in-the-preferences-domain]],
  [[0002-remove-every-stored-kind-in-one-transaction-through-a-reset-port]],
  [[0004-re-seed-the-first-launch-state-in-place]]
