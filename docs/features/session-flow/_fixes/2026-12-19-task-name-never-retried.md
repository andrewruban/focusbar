---
slug: session-flow
date: 2026-12-19
triage: regression
acs: [AC-04, AC-10]
commit: (this commit)
recurrence_of: none
---

# Fix: a task name that failed to save was never tried again

## Symptom

When a focus the Engineer had titled by hand completes, its title is recorded for the picker's
recent-task suggestions (AC-04). If that one write failed, nothing tried it again. The name never
reached the suggestions, and the "Your note, task name, or sound setting couldn't be saved" banner
stayed until it was dismissed, the app relaunched, or another name happened to save — even with
the store working again. Not reported from the running app. It was found in review (session-flow
review round 4, R4-F12; round 5, R5-F15) and carried in every part report's §11 since part 8.

## Root cause

The record is written automatically from the coordinator's transition path. A failure was counted
and shown, but the name itself was dropped, so there was nothing to retry. Every other enrichment
write has a retry by the Engineer's own hand: a note prompt is offered again, and a toggle can be
flipped again.

## Triage

**Regression** against AC-04: a manually typed name is added to the history. AC-10 says a write
failure is told plainly, and that held. What did not hold is AC-04 itself, after a transient
failure.

## The pinning test

`TaskNameRetryTests` (integration level, through the production popover-open hook with a stand-in
store that refuses task names on demand). Red run before the fix:

> `Expectation failed: await eventually { await rig.enrichmentStore.recordedNames == ["write the report"] }`
> `Expectation failed: await eventually { rig.coordinator.pendingNotice != .enrichmentWriteFailure }`

`nameThatFailsAgainIsKept` pins that a name failing again keeps the banner up and is tried at the
next open too.

## The fix

- A failed name is kept in `SessionPersistenceCoordinator.unsavedTaskNames`. It is not kept for a
  non-durable store, where every retry would fail and the degraded-store banner already speaks.
- The three record sites (the live transition, the wake reconcile, the restore reconcile) go
  through one function, `recordTaskName`, which keeps the name on failure.
- `retryUnsavedTaskNames()` tries every kept name again. The popover-open hook calls it before the
  notices are re-read, so a name that saves now takes its banner down before it is shown.
- A retried name is stamped as used at the retry, so it can sort above a name saved in between.
  This was accepted.

## Spec patch

None — AC-04 and AC-10 are right as written.

## What is verified and what is not

- Verified by test: the next popover open saves the name and the banner goes; a name that fails
  again is kept, and the banner stays.
- **Not verified:** in the running app. There is no way to make the real store refuse one write.

## Follow-ups

- Kept names are lost on quit. The session itself is saved; only the suggestion is lost.
