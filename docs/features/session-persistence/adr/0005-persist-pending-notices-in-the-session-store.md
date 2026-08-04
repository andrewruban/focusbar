---
status: Accepted
owner: "Architect / Tech Lead"
reviewers: ["Tech Lead"]
updated_at: "2026-08-04"
feature_size: "M"
ticket: "ROADMAP Month 2 — v0.2.0 persistence & restore (trust gate, N1)"
---

# 0005 — Persist pending notices in the session store

- **Status:** Accepted
- **Date:** 2026-08-04
- **Deciders:** Architect / Tech Lead, with the developer during the design walk

## Context

FocusBar is a menu-bar agent with no window at launch (`LSUIElement: true`). The clarify pass
therefore redefined this feature's user-facing notices — the restore banner (AC-01), the "could not
restore" notice (AC-05), the damaged-history notice (AC-05b) and the write-failure warning (AC-10) —
as **queued rather than timed**: each waits for the Engineer's next popover open, clears when seen or
dismissed, and **survives a further relaunch** if it was never shown.

That last clause is the architectural part. It means the "there is an unshown notice" flag is itself
durable state — and it is the only durable state in the feature that is neither the live snapshot nor
a completed focus.

## Decision drivers

- Spec **AC-01 / AC-05 / AC-05b / AC-10** — a notice is never discarded unseen, and survives relaunch.
- Spec **US-04** — the Engineer is told plainly when a session could not be restored; a lost notice silently defeats the user story.
- **§2 Conventions** — one storage mechanism, one migration history, one sandbox boundary.
- **ADR-0002** — the store already exists and already commits atomically.

## Considered options

1. **In the same SwiftData store** — a small pending-notice record in `SchemaV1`, written and cleared through the same context as everything else.
2. **In `UserDefaults`** — an independent flag, outside the store and outside its transactions.

## Decision outcome

**Chosen: Option 1 — the same store.** It keeps the feature to a single durable-state mechanism, so
there is one schema to migrate, one place a backup captures, and one boundary to review. It also lets
the flag be set in the *same* transaction as the restore it describes, which removes the anomaly
Option 2 permits: a session restored successfully while the banner announcing it is lost to a hard
kill (`UserDefaults` writes are coalesced and asynchronous, so that window is real).

## Consequences

**Positive**
- One durable-state mechanism for the whole feature; one migration history; one thing to secure and back up.
- The notice flag and the event it describes commit together — no "restored but forgot to say so" state.
- Clearing a seen notice is an ordinary store write on an existing path.

**Negative**
- The schema now holds a small amount of **UI state**, not purely domain data. Accepted deliberately: the alternative splits durable state across two mechanisms to keep the schema pure, which is the worse trade for a trust-gate feature.

**Neutral**
- **The one case this cannot cover, stated honestly:** if the store itself is unreadable — precisely the AC-05 scenario — the pending flag cannot be read from it either. The flow handles this without needing a second mechanism: the app discovers the failure *during that same launch*, recreates a fresh store, and writes the pending notice into the new store. Only if creating the store also fails does the notice degrade to in-memory for that session, and in that state the app has bigger news to deliver (AC-10). This limit is recorded in §11.

## Links

- Spec: [[../spec.md]] — AC-01, AC-05, AC-05b, AC-10, US-04
- SAD: [[../sad.md]] §8
- Related: [[0002-hold-the-live-snapshot-and-the-history-in-one-transactional-store]]
