---
slug: settings-presets
date: 2026-12-19
triage: regression
acs: [AC-11]
commit: (this commit)
recurrence_of: none
---

# Fix: opening the store at launch had no time limit

## Symptom

At launch `AppComposition.makeStoreContainer` opened the on-disk store on the main thread with no
limit, migrating it first when it was older than `SchemaV4`. An open or migration that hung left
the app frozen, with no message, for as long as it hung. Expected (AC-11): when the history cannot
be opened or brought up to date, the app says so and does not block. Not reported from the running
app. It was found in review (settings-presets review round 3, H10), entered `sad.md` §11 as a debt
with its mitigation named, and was carried in every part report's §11 since part 3.

## Root cause

`try? ModelContainer(…)` on the main thread. AC-11's notice fires only when the open fails, and an
open that never returns never fails.

## The pinning test

`StoreOpenTimeoutTests.openPastTheBoundFallsBack` (integration level, `makeStoreContainer` with the
open replaced by one that takes three seconds and then returns a working container). Red run before
the fix:

> `Expectation failed: !resolved.isDurable`
> `Expectation failed: waited < .seconds(2)`

Launch waited the full three seconds and reported the result as durable.
`openWithinTheBoundIsUsed` pins that an open finishing in time is still used as the durable store.

## The fix

`makeStoreContainer` runs the open through `AppComposition.resultWithin`. That function starts the
open on a thread of its own and waits at most `storeOpenTimeout` for it. Past that it gives up, and
`makeStoreContainer` takes its existing in-memory branch. `isDurable` is `false`, so the composition
root calls `markStoreNotDurable()` and AC-11's "history could not be opened" notice fires. This is
the mitigation `sad.md` §11 named for this debt.

The open itself cannot be cancelled. It runs on, and its result is dropped. If it was a migration
that would have finished, it either finishes in the background, so the next launch opens the
migrated store, or it is ended with the process at quit. Before this fix, force-quitting a launch
frozen on the same migration ended it the same way.

**The bound is 10 s, not spec §6's 2000 ms upgrade budget.** An open cut off by the bound loses
this launch's sessions to the in-memory store. That is worth it for a hang, but too high a price
for an open that is merely slow on a busy disk at login. The budget stays enforced by the CI
benchmark only, as before. Both the value and the choice are the author's, made under the owner's
standing instruction to pick the recommended option — not an owner decision.

## Spec patch

None to AC-11 — it was right. The NFR row of spec §6, which said the open had no code-level bound,
now says that a hang is bounded and the budget is still not enforced at runtime. The same correction
is in `sad.md` §10 QG-3 and its §11 row, in `test-plan.md`, and in a note on task T8. T8 listed a
bound it did not deliver.

## What is verified and what is not

- Verified by test: an open that outlasts the bound is dropped and reported as not durable, and
  launch does not wait for it; an open within the bound is used.
- **Not verified:** a real migration hanging in the running app. There is no hanging migration to
  run, and the test stands in for the open itself.

## Follow-ups

- An open slower than 2000 ms but faster than 10 s completes durable with no notice. Whether the
  budget should be enforced at runtime is open to the owner (`sad.md` §11).
- The open still blocks the main thread for up to the bound. Launch needs the store before it can
  publish the coordinator, so it has nothing else to do in that time. The status item is already up
  but does not respond until the open finishes or the bound is reached.
