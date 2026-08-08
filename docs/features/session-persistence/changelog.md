# Changelog — session-persistence

## session-persistence — durable sessions, the trust gate (N1)

**What:** FocusBar no longer forgets. A running or paused focus (or overtime, break, or the rest
between segments) survives quitting the app, a crash, or the Mac sleeping and waking — the menu bar
comes back showing the *correct* current state, computed from real elapsed wall-clock time, never
capped. Every focus that finishes — live or while the app was closed — is appended once, forever, to
a durable history. If a previous session couldn't be restored, or the store can't currently be
written, the Engineer is told plainly instead of being left to wonder.

**Why:** the roadmap's Month 2 trust gate (N1 — "never lose a session"); see
[spec](./spec.md) §1–§2. Everything downstream (presets, notifications, the Today worklog, v1,
analytics) assumes a durable session history exists. Key decisions:
[ADR-0001](./adr/0001-enable-app-sandbox-before-the-first-persisted-write.md) (App Sandbox enabled
before the first persisted write — the access boundary for AC-08 exists from day one, not bolted on),
[ADR-0002](./adr/0002-hold-the-live-snapshot-and-the-history-in-one-transactional-store.md) (the live
snapshot and the completed-focus history share one transactional SwiftData store, so the
completion-record write and the live-session advance commit atomically — the AC-06/AC-06b
exactly-once guarantee),
[ADR-0003](./adr/0003-put-the-swiftdata-adapter-in-a-new-focusdata-package.md) (the persistence
adapter lives in its own `FocusData` package, keeping `FocusCore` free of any storage dependency),
[ADR-0004](./adr/0004-detect-writes-in-a-coordinator-that-compares-the-state-case.md) (a coordinator
decides *whether* to write by comparing `TimerState` cases, not by trusting call sites — 0 writes per
tick, ≤1 per real transition), [ADR-0005](./adr/0005-persist-pending-notices-in-the-session-store.md)
(the AC-01/AC-05/AC-10 notices ride in the same store and the same write as the state they announce,
so a notice can never desync from the session it describes).

**How to use:** nothing changes in how the Engineer starts a focus — persistence is invisible until
it matters. It surfaces as: a dismissable "session resumed" confirmation the next time the popover
opens after a relaunch (AC-01); silent realignment on wake, no confirmation (AC-02); a "couldn't
restore" notice if the retained snapshot was unreadable (AC-05); a "some history records could not be
read" notice if part of the history was damaged (AC-05b); and a "this session currently can't be
saved" notice after two consecutive failed writes (AC-10). The completed-focus history itself has no
UI yet — reading it is Month 5's Today view (§3 non-goals).

**Operational notes:**
- Migration: none to run — SwiftData's `SchemaV1` (`docs/features/session-persistence/data-model.md`)
  creates `StoredLiveSnapshot` and `StoredFocusSession` on first launch; there is no prior schema to
  migrate from.
- Feature flag / config: none. Persistence is always on; there is no opt-out (durability is the trust
  gate, not an optional behavior).
- Rollback: revert the branch. The store is additive and per-device (App Sandbox container); no
  server-side or shared state to unwind.

**Acceptance criteria delivered:** AC-01, AC-02, AC-03, AC-04, AC-05, AC-05b, AC-06, AC-06b, AC-07,
AC-08, AC-09, AC-09b, AC-10 — resume-after-quit/crash, silent sleep/wake realignment, durable
completed-focus history, completion-while-closed, unreadable-snapshot notice, damaged-history
partial-loss notice, exactly-once completion recording, single-live-session (no ghosts),
App-Sandbox-only data residency, engine-is-the-authority restore, backward-clock tolerance, and the
persistently-failing-write notice.
