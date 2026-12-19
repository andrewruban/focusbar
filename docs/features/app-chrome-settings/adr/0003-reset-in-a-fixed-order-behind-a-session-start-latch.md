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
- Spec AC-13: a failure leaves every session, note and setting — and open at login — as it was;
  open at login is turned off only once the local data is gone.
- Spec AC-14: refused before confirmation when the store is not durable this launch.
- Spec AC-16: macOS refusing to turn open at login off does not undo the reset.
- Spec §6 "Reset completeness": 0 records afterwards.

The spec fixes the order — the store before open at login — and that no session may start. What
it leaves open is how the "nothing else touches the store meanwhile" guarantee is made, and how
AC-13 is kept when the one failing step fails.

## Considered options

1. **A latch, store first.** On confirm, on the main actor and before any `await`: refuse if a
   session is in progress, the stored data is not reachable, or the launch restore has not
   finished; otherwise take a latch. While it is held, `SessionController` refuses every command
   that starts a segment; the coordinator suppresses the writes of state changes, holds new
   enrichment and settings writes in arrival order, and defers wake realignment. Drain the session
   chain and in-flight enrichment writes, then remove the store's contents in one transaction
   (ADR-0002). On failure: replay the held writes, run any deferred realignment, release the latch,
   stop. On success: discard the held writes, clear the preferences, re-seed the live models
   (ADR-0004), return the engine to idle with its write suppressed, release the latch, then turn
   open at login off.
2. **A coordinator-wide maintenance mode** that refuses every write and every command — including
   Pause, Stop and a note save — for the duration, with the refusal surfaced as a failure.
3. **Copy, then restore on failure.** Copy the store's files aside, remove, and on failure copy
   them back, so the removal need not be one transaction.

## Decision outcome

**Chosen:** Option 1. Option 2 turns the Engineer's ordinary actions into reported failures for
up to two seconds and would raise the write-failure notice for writes nothing actually failed.
Option 3 copies files under a live container and restores them under it, the riskiest way to
touch the store, and still needs the latch to stop new writes in between. Holding rather than
refusing the off-chain writes keeps AC-13's "nothing changed" true even for a note saved while
the reset ran: it is written after a failed reset, and is moot after a successful one.

## Consequences

**Positive**
- AC-13 holds by construction: the store transaction is the first change, and every write that
  arrived meanwhile is replayed if it fails.
- The store is empty at the end: the return to idle is applied with its write suppressed and held
  writes are discarded, so a fresh install and a reset look the same on disk.

**Negative**
- The latch must be released, and held writes replayed or discarded, on every exit path, including
  a thrown error, or the timer can never start again. Release is by `defer` in the one function
  that takes the latch, and a test drives the failure path.
- Three new behaviours in the coordinator while the latch is held — suppression, holding, deferral
  — each tested both ways.
- The reset is not offered in the first instants of a launch, until the restore has finished.

**Neutral**
- The latch also covers the global hotkeys of a later Month 6 slice, since every start goes through
  `SessionController`.

## Links

- Spec: [[../spec.md]] AC-11 to AC-16
- SAD: [[../sad.md]] §4 (choice 3), §6
- Related ADR: [[0001-keep-presentation-preferences-in-the-preferences-domain]],
  [[0002-remove-every-stored-kind-in-one-transaction-through-a-reset-port]],
  [[0004-re-seed-the-first-launch-state-in-place]]
