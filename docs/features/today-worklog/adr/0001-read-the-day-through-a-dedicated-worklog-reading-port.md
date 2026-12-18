---
status: Accepted
owner: "Andrii R"
reviewers: []
updated_at: "2026-12-17"
feature_size: "M"
ticket: "today-worklog"
---

# 0001 — Read the day through a dedicated WorklogReading port in FocusData

- **Status:** Accepted
- **Date:** 2026-12-17
- **Deciders:** the SAD's author, under the owner's standing instruction of 2026-12-17 to take the
  recommended option. Not individually reviewed by the owner (Andrii R).

## Context

The Today view needs the sessions recorded inside one day, each with its recording time, its three
durations, its focus intent and its post-session note. No existing read supplies that.
`SessionStoring.loadHistory()` returns every session as a `FocusSession`, a frozen engine type with
no timestamp and no note. `SessionEnrichmentStoring` can say whether a note was resolved
(`noteResolutionStatus(for:)`) but cannot return its text. The note is a separate
`StoredSessionNote` row joined to `StoredFocusSession` only by a shared id.

## Decision drivers

- Quality goal 1, truthful figures: a line and its note must come from one consistent read.
- `FocusCore`'s public API is frozen and storage-free (SAD §2); `FocusSession` must not grow a date.
- Spec §6: the Today view is ready in ≤ 100 ms p95 with 1 500 stored sessions, 50 of them today.
- Convention: ports the engine never consults live in `FocusData` (`session-flow` ADR-0002).

## Considered options

1. **A new read-only port, `WorklogReading`, in `FocusData`** — one method returning the entries
   recorded in an interval, plus a count of damaged rows in that interval; implemented by a new
   `WorklogStore` actor over the app's shared `ModelContainer`.
2. **Extend `SessionStoring` in `FocusCore`** with a dated read. The port has been extended before
   (`updateSessionTitle`), so this is possible, but it needs a new public engine type carrying a
   date and a note, which changes the frozen contract for something the engine never uses.
3. **Extend `SessionEnrichmentStoring`** with a bulk note-text read and add a separate dated session
   read elsewhere — two reads the caller must join, taken at two moments.

## Decision outcome

**Chosen:** Option 1. It is the only option that returns lines and notes from one fetch context
without touching the frozen engine contract, and a port with no write method cannot be misused to
write around the coordinator.

The contract:

- `WorklogEntry` — `id`, `recordedAt` (the stored `completedAt`), `planned`, `actual`, `overtime`,
  `title`, `note`. A value type in `FocusData`; it is not a `FocusSession` and does not replace it.
- `WorklogDayRead` — `entries`, oldest first, and `damagedCount`.
- `WorklogReading.entries(recordedFrom:before:)` — half-open: a row belongs to the result when
  `start ≤ completedAt < end`.
- A row whose durations fail the validation `StoredFocusSession.asDomainRecord()` already applies is
  left out of `entries` and counted in `damagedCount`. Its `completedAt` is still readable, which is
  what lets the count be limited to the requested day (spec AC-13).

## Consequences

**Positive**
- The Today read is one predicate fetch of the day's rows plus one fetch of their notes, instead of
  a full-history load.
- `FocusCore` and both existing ports are unchanged; no existing conformer or test double changes.

**Negative**
- A fourth store actor shares the container, and the damaged-row rule is now applied in two places
  (`SessionStore.loadHistory` and `WorklogStore`); both must call the same validation, not copy it.
- The port does not serve `NotePromptModel.refresh()`, so `session-flow`'s debt R2-F16 stays open
  (SAD §11).

**Neutral**
- No index is added for `completedAt` here; whether one is needed at the spec's data volume is the
  `data-model` stage's call, against the latency row above.

## Links

- Spec: [[../spec.md]] US-01, US-02; AC-01, AC-02, AC-06, AC-08, AC-13; §8 (read path)
- SAD: [[../sad.md]] §4
- Related ADR: [[0002-let-the-coordinator-read-the-day-and-judge-its-completeness]]
