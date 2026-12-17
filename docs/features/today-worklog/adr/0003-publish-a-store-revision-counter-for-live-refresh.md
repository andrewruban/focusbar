---
status: Accepted
owner: "Andrii R"
reviewers: []
updated_at: "2026-12-17"
feature_size: "M"
ticket: "today-worklog"
---

# 0003 — Publish a store-revision counter from the coordinator for live refresh

- **Status:** Accepted
- **Date:** 2026-12-17
- **Deciders:** the SAD's author, under the owner's standing instruction of 2026-12-17 to take the
  recommended option. Not individually reviewed by the owner (Andrii R).

## Context

Spec AC-04 and AC-08 require a visible Today view to show a newly saved session, note or inherited
intent within one second, without reopening the popover. Nothing announces all of those saves today. The
coordinator's `addObserver` callbacks run after a transition's write has returned — `attach(to:)`
fans out after `performTransitionWrite(emitting:)` — but they run whether or not that write landed,
and they do not run for a note, a title or a preference write: `attachNote` returns its outcome to
its caller only. The popover's
other models refresh on `PopoverOpenSignal`, that is, only when the popover opens.

## Decision drivers

- Spec §6: live update of a visible Today view in ≤ 1 s from the save.
- Spec AC-04: the view reports only what the store holds, so the trigger must follow a write that
  landed, not the transition that caused it.
- Spec §6: 0 additional reads of stored sessions when the popover opens on the Timer side.

## Considered options

1. **An observable `storeRevision` integer on the coordinator**, incremented after each write the
   Today view can show. The same shape as `PopoverOpenSignal.count`.
2. **Register the Today model as a coordinator observer** and re-read on every state transition —
   covers a saved session, but never a note, an inherited intent or the preference, so a second
   mechanism would still be needed for those.
3. **Re-read on a timer** while the Today view is visible, piggybacking on the one-second tick.

## Decision outcome

**Chosen:** Option 1. It fires exactly when the stored data changes, costs nothing while the Today
view is hidden, and needs no new mechanism — the view already observes the coordinator.

`storeRevision` is incremented after: a completed-focus record that landed; a title write that
landed (the inherited intent of a chained focus); a note attach that saved; an overtime-as-focus
preference write that saved; and a completed-focus record that **failed**, so that a visible Today
view re-reads and shows the incompleteness statement. The Today model re-reads only while the Today
side is showing.

The day boundary is not a store change and is handled by the model: while the Today side is showing
it waits, through an injected sleeper, until the next local midnight and re-reads; it also re-reads
on `NSCalendarDayChanged`, `NSSystemTimeZoneDidChange` and `NSSystemClockDidChange`. The timer is
the primary mechanism because the documentation for `NSCalendarDayChanged` states that there are no
guarantees about the timeliness of its delivery, while spec §6 requires the change within 60 s.

## Consequences

**Positive**
- One signal covers sessions, notes, intents and the preference; a future write the view should
  reflect needs one increment.
- A hidden Today view does no work, which keeps the Timer-side popover-open path at zero added reads.

**Negative**
- Every write path that should refresh the view must remember to increment. A missed increment is a
  stale view, not a crash; each increment therefore needs its own test.

**Neutral**
- Polling (option 3) would also have met the one-second budget; it was rejected for reading the
  store sixty times a minute to learn that nothing changed.

## Links

- Spec: [[../spec.md]] US-01, US-02; AC-04, AC-05, AC-08, AC-16
- SAD: [[../sad.md]] §4
- Related ADR: [[0002-let-the-coordinator-read-the-day-and-judge-its-completeness]]
