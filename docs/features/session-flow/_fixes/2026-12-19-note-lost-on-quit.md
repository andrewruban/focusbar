---
slug: session-flow
date: 2026-12-19
triage: regression
acs: [AC-12]
commit: (this commit)
recurrence_of: none
---

# Fix: quitting while a note was being saved could lose the note

## Symptom

Saving a note in the post-session prompt and quitting at once — ⌘Q, the popover's quit control or
the status item's menu — could end the process before the note reached the store. Expected: a
submitted note is in the store when the app has quit. Not reported from the running app. It was
found in review (session-flow review round 5, R5-F16) and carried as a known issue in every part
report's §11 since part 8. When the note did not land, the prompt for that session came back on the
next launch, but the typed text was gone. Scope: anyone who quits within the moment a note save
takes.

## Root cause

Quitting asks `AppComposition.terminate` to hold the reply until
`SessionPersistenceCoordinator.flushBeforeExit()` returns. That function drained only the session
write chain (`pendingWrite`) and the wake chain (`pendingWake`). A note is written by
`performEnrichmentWrite`, which is on neither chain, so nothing in the exit path waited for it. The
coordinator's own doc on `pendingWrite` said so.

## The pinning test

`SessionPersistenceNoteExitTests.exitFlushWaitsForAnInFlightNote` (integration level, coordinator
against a stand-in store). It holds a note write in the store, starts the exit flush, and records
how many notes the store holds at the moment the flush returns.

Red run before the fix:

> `Expectation failed: await notesWhenFlushReturned.value == 1`

The flush returned while the note was still held, with nothing in the store.

`failedNoteSaveDoesNotHoldTheFlush` pins the other side: a note save that throws does not leave the
flush waiting. It passed before the fix too, which is expected — before the fix, nothing waited at
all.

## The fix

`performEnrichmentWrite` runs each write through `countedEnrichmentWrite`, which counts it while it
is in flight. The count drops on a throw as well as a return. `flushBeforeExit()` first waits until
that count is zero (`drainEnrichmentWrites`), then drains the chains as before. The wait comes
before every early return in the function. A write that hangs is cut off by
`terminateFlushTimeout`, which already bounds the whole flush.

The enrichment writes are counted rather than chained because they go to other tables, with no
order to keep among them or against the session chain.

## Spec patch

None — AC-12 says a submitted note attaches to that completed session. A note lost at quit was a
violation of it, not a case it left open.

## What is verified and what is not

- Verified by test: the exit flush returns only after a note save in flight has landed, and a
  failed save does not hold it.
- **Not verified:** quitting the running app mid-save. A note save takes milliseconds, and there is
  no way to time a quit into that moment by hand.

## Follow-ups

- The other enrichment writes (task name, history removal, sound mute, worklog preference) are
  counted by the same path, so the flush waits for them too. Only the note has a test.
