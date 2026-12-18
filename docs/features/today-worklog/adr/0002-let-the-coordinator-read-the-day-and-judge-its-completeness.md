---
status: Accepted
owner: "Andrii R"
reviewers: []
updated_at: "2026-12-17"
feature_size: "M"
ticket: "today-worklog"
---

# 0002 — Let the coordinator read the day and judge its completeness

- **Status:** Accepted
- **Date:** 2026-12-17
- **Deciders:** the SAD's author, under the owner's standing instruction of 2026-12-17 to take the
  recommended option. Not individually reviewed by the owner (Andrii R).

## Context

Spec AC-13 names three conditions under which today's record is known to be incomplete: a damaged
row recorded today, a store that could not be opened at launch (the app is running on an in-memory
fallback), and a focus that completed during this launch but whose record failed to save. AC-12 is a
fourth, different outcome: the read itself fails. The first condition is known to the read; the
second and third are known only to `SessionPersistenceCoordinator` (`markStoreNotDurable()`,
and the `catch` in `performTransitionWrite(emitting:)`, which today counts the failure and drops the
record — nothing retries it). Today the coordinator wraps writes only; `NotePromptModel` reads the
stores directly.

## Decision drivers

- Quality goal 1: the incompleteness statement must not depend on a notice banner, which the
  Engineer can dismiss (spec AC-13).
- `CLAUDE.md`: the coordinator is the only path to the store.
- The Today model should need one collaborator for everything it reads, not three.

## Considered options

1. **The coordinator exposes `readWorklogDay(from:before:)`** and returns either the entries with a
   set of incompleteness reasons, or a failure.
2. **The Today model reads `WorklogReading` directly**, as `NotePromptModel` reads its stores, and
   asks the coordinator separately for durability and failure state.
3. **Derive incompleteness from `allPendingNotices`** — reuse the banner state as the signal.

## Decision outcome

**Chosen:** Option 1. The three conditions are combined in the one type that knows all of them, and
the result is independent of banner state, which option 3 cannot offer because a dismissed notice is
gone.

The coordinator gains:

- `readWorklogDay(from:before:) async -> WorklogDayOutcome`, where the outcome is
  `.loaded(WorklogDayRead, incomplete: Set<WorklogIncompleteness>)` or `.failed`.
- `WorklogIncompleteness` — `damagedRecord` (the read's `damagedCount` is above zero),
  `storeNotDurable` (the store was marked not durable this launch), `unsavedCompletion` (a
  completed-focus write failed during this launch at a moment inside the requested interval).
- A record of the last failed completed-focus write's time, stamped in
  `performTransitionWrite(emitting:)`'s failure path, only when a session was being recorded.
- `loadOvertimeCountsAsFocus() async -> Bool`, so that the Today model and the settings model read
  the preference through the coordinator too; a failed read answers `true`, the default.
- Two new dependencies. The coordinator takes no `Clock` today — neither
  `SessionPersistenceCoordinator.init` nor `AppComposition.makePersistence` has one — so stamping
  the failure time means adding it. Both the worklog store and the `Clock` are parameters that
  `makePersistence` requires, not defaulted optionals.

## Consequences

**Positive**
- AC-12 and AC-13 are distinguishable by construction: `.failed` against `.loaded` with reasons.
- A store that could not be opened still yields this launch's sessions (the fallback container is
  read like any other), marked `storeNotDurable` — the behaviour spec AC-13 asks for.

**Negative**
- The knowledge that a completion was lost lives in memory. After a relaunch the day reads as
  complete although a session is missing; the spec's wording ("during this launch") accepts this,
  and SAD §11 records it.
- The coordinator, already the largest type in the app, grows a read responsibility.

**Neutral**
- Spec AC-13 says a failed save stops raising the statement "once the record is saved". No retry
  exists, so in practice the condition lasts until the day ends or the app quits. If a retry is
  added later the clause starts to matter; nothing here blocks it.

## As built (amended during implementation, 2026-12-17)

The decision stands. Two details of "The coordinator gains" above were written before the code and
are corrected here rather than edited in place:

- **Where the failure time is stamped.** Not only in `performTransitionWrite(emitting:)`. A
  completed focus can also be recorded by a reconcile — in `restore()` (both its preview branch and
  its main branch) and in `performWakeRealignment()` — and a failure there loses a session of today
  just as a live one does. All of them call `noteUnsavedCompletion()`, each only when a session was
  being recorded. Pinned by `SessionPersistenceWorklogReconcileTests`.
- **Which parameters are required.** `AppComposition.makePersistence` requires both the worklog
  store and the `Clock`, as stated. `SessionPersistenceCoordinator.init` defaults them
  (`worklogStore: nil`, `clock: SystemClock()`), like its other optional stores, so the several
  hundred existing coordinator tests that have no worklog did not have to change. A coordinator
  built without a worklog store answers `readWorklogDay` with `.failed`, never with an empty day.
- **A preference that cannot be read (amended in review, 2026-12-17).** Not "`true`, the default",
  as stated above. `loadOvertimeCountsAsFocus()` returns `Bool?`: `nil` when the read threw or
  there is no worklog store, `true` only when the store has no saved preference. The Today model
  treats `nil` as a failed read of the day (spec AC-12). The settings model keeps the value it
  shows, and until a read or a save has succeeded once (`WorklogSettingsModel.isKnown`) the toggle
  is disabled, because the value shown before the first successful read is only a placeholder. Answering the default made a stored "off" silently read as "on", with the total shown and
  copied as fact. Pinned by `SessionPersistenceWorklogPreferenceTests`, `TodayModelLoadTests`
  (`failedPreferenceReadIsFailed`) and `WorklogSettingsTests` (`failedRefreshKeepsTheShownValue`,
  `toggleIsDisabledUntilTheValueIsKnown`, `saveMakesTheValueKnown`).

## Links

- Spec: [[../spec.md]] US-05; AC-03b, AC-04, AC-12, AC-13
- SAD: [[../sad.md]] §4
- Related ADR: [[0001-read-the-day-through-a-dedicated-worklog-reading-port]],
  [[0003-publish-a-store-revision-counter-for-live-refresh]]
