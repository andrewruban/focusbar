---
status: Draft
owner: "PM + Tech Lead"
reviewers: ["Tech Lead", "Security Lead"]
updated_at: "2026-08-04"
feature_size: "M"
---

# Spec — session-persistence

> **Glossary:** [CONTEXT](./CONTEXT.md) · project-wide engine terms in
> [`timer-core/contracts/public-api.md`](../timer-core/contracts/public-api.md).
> **Reference modules / docs used:** `ROADMAP.md` Month 2 (`v0.2.0`), `docs/architecture-map.md`
> (stack + persistence conventions), the frozen `timer-core` public-API contract
> (`reconcile` / `snapshot` / `Snapshot` / `FocusSession`), and the `menu-bar-mvp` spec (the app
> surface this feature persists behind). No competitive research — persistence for a local-first,
> offline, single-user app has no competitive surface (internal infrastructure).

## 1. Context

FocusBar today is amnesiac. The `menu-bar-mvp` (`v0.1.0`) runs a full focus → overtime → break
loop, but the live session lives only in memory: quit the app, let the Mac sleep, or crash, and the
running timer — and every focus the Engineer has completed — is gone. For a deep-work tool whose
whole promise is a **truthful record of the work you did**, silent loss is the one failure that
breaks trust outright. This feature is for the **Engineer** — the single local person running focus
sessions from the menu bar.

Now is the moment because it is the roadmap's explicit **trust gate** (Month 2, requirement N1:
"never lose a session"). Everything downstream — presets (M3), the notification-driven loop (M4),
the Today worklog (M5), the v1 launch (M6), and paid analytics (M8) — assumes a durable session
history exists. Building those on an amnesiac core would mean reworking them later; persistence has
to land first.

The committed approach: persist two things, each on write, atomically. (1) The **live session** is
serialized to a single **live snapshot** on every state *transition* (start / pause / resume /
completion / cancellation — never on a tick); on launch the app restores it by feeding it through
the frozen engine's `reconcile`, rebuilding the correct state from wall-clock elapsed, and shows a
brief confirmation. On wake the app performs the same alignment **silently**, with no confirmation.
(2) Every **completed focus** is appended to a durable, indefinitely-retained history as a
**completed-session record**. The engine's restore contract already exists and is frozen; this
feature is the durable storage and the app-lifecycle wiring around it — it adds no engine behavior.

Restored overtime is **never capped**: if the Mac slept for days with a focus in overtime, the app
shows exactly the accrued overtime the engine reports. Any cap would mean the app second-guessing
`reconcile`, which AC-09 forbids outright.

Traceability context: the restore semantics are the engine's, not this feature's — `reconcile` is a
pure total function of `(snapshot, now)` already specified and tested in
[`timer-core`](../timer-core/contracts/public-api.md#3-reconcile_--the-trust-critical-restore-contract-n1).
This spec governs *what the Engineer observes* around durability and restore; the `Snapshot` and
`FocusSession` shapes are owned upstream.

## 2. Goals

- **No session is ever silently lost** — an interrupted in-progress session is restored to its
  correct live state on the next launch or wake, and every completed focus survives relaunch.
- **The Engineer trusts the record is exact** — a completed focus appears exactly once (never
  duplicated, never dropped), even across a crash at the worst moment.
- **Durability is invisible until it matters** — persistence adds no perceptible latency and no
  extra work while merely counting; the Engineer only notices it as a reassuring restore, or an
  honest notice when a restore genuinely can't happen.

## 3. Non-goals

- **Persisting user settings / presets** — default durations, the overtime toggle, and presets stay
  as in-memory defaults this month; they become durable in Month 3 (keeps the trust gate scoped to
  session state).
- **Changing any engine behavior** — `reconcile`, `snapshot`, overtime, and the state machine are
  frozen; this feature only stores and re-feeds their values (protects `timer-core`'s SDD record).
- **Cloud sync, backup, or multi-device** — the app is local-first and offline (N4); the store lives
  on-device only, with no network, account, or export this month.
- **A history browser / worklog UI** — reading and presenting the stored history is Month 5's Today
  view; Month 2 only guarantees the records exist and are correct.
- **Defending against two FocusBar instances running at once** — the app assumes exactly one
  instance, the norm for a menu-bar agent; two copies writing the same store is out of scope and
  undefined this month (keeps the trust gate scoped to durability, not process lifecycle).

## 4. User stories

### US-01: Resume an interrupted session

**As an** Engineer
**I want** my in-progress focus session to come back exactly where it was after I quit or the app crashes
**So that** an interruption never costs me my running timer or my place in the cycle.

### US-02: Keep every completed focus

**As an** Engineer
**I want** each focus I finish to be saved permanently
**So that** I have a durable record of the work I actually did.

### US-03: Survive sleep and wake

**As an** Engineer
**I want** my session to still be correct after the Mac sleeps and wakes
**So that** closing the lid mid-focus doesn't desync or lose my timer.

### US-04: Understand a failed restore

**As an** Engineer
**I want** to be told plainly when a previous session couldn't be restored
**So that** I'm never left silently wondering where my session went.

### US-05: Trust the record is exact

**As an** Engineer
**I want** my completed-focus history to be free of duplicates and stale ghosts
**So that** the totals I rely on are truthful.

### US-06: Keep my data private to this app

**As an** Engineer
**I want** my session data stored only within FocusBar's own sandbox
**So that** what and when I worked isn't readable by other apps on my Mac.

## 5. Acceptance criteria

### AC-01 (US-01) — happy path

**Given** an Engineer has a focus running (or in overtime, paused, on a break, or resting between
segments) and FocusBar is then quit or terminated
**When** the Engineer relaunches FocusBar
**Then** the menu bar shows the session at its correct current time — a focus advanced by the elapsed
time, or already in overtime if its planned length passed — and a dismissable confirmation that the
session was resumed is shown the next time the Engineer opens the popover, waiting there until it is
seen or dismissed (it is never discarded unseen, and survives a further relaunch if it was not).

### AC-02 (US-03) — happy path

**Given** an Engineer has a focus running and the Mac goes to sleep and later wakes with FocusBar
still open
**When** the Engineer next looks at the menu bar
**Then** the timer reflects the real elapsed time across the sleep — counting down if time remains,
or already in overtime if the planned length passed while asleep — with no desync, and **no
confirmation is shown**: waking aligns the session silently, however many times the Mac wakes. If a
focus finished while the Mac was asleep, it is recorded exactly as a launch-time restore would
record it.

### AC-03 (US-02) — happy path

**Given** an Engineer completes a focus (it reaches zero, or they finish overtime, or they end it
early)
**When** the Engineer later quits and relaunches FocusBar
**Then** that completed focus is still present in the stored history with its planned, actual, and
overtime values and any title it was given.

### AC-04 (US-01) — happy path (completed while closed)

**Given** an Engineer had a focus running with overtime turned off, quit FocusBar, and the focus's
planned length passed while the app was closed
**When** the Engineer relaunches FocusBar
**Then** the focus is recorded as completed exactly as if it had finished live, and the app opens to
the state that follows a finished focus (resting, ready to start the next segment).

### AC-05 (US-04) — error path

**Given** the retained live snapshot is unreadable — its stored data is corrupt or was written by an
incompatible version of the app
**When** the Engineer launches FocusBar
**Then** the app starts cleanly with no running timer and, the next time the Engineer opens the
popover, shows exactly one non-alarming notice that the previous session couldn't be restored and was
reset — the notice waits until it is seen or dismissed rather than expiring unseen, and appears once
per unrestorable snapshot, not once per launch. The completed-focus history remains intact and
unaffected.

### AC-05b (US-05) — error path (history store damaged)

**Given** part of the stored completed-focus history is unreadable — damaged on disk, or truncated
by an interrupted write
**When** the Engineer launches FocusBar
**Then** only the damaged records are lost: every other completed focus in the history is still
readable and still counted, the app starts normally, and the Engineer is told plainly that some
records could not be read — a single damaged record never costs the Engineer the whole history.

### AC-06 (US-05) — domain invariant (exactly-once)

**Given** an Engineer's focus finished and was recorded, but FocusBar crashed before it could re-save
the live snapshot, so the snapshot still describes that focus as finishing
**When** the Engineer relaunches and the session is restored
**Then** the completed focus appears in the history exactly once — the restore recognises that this
finished focus is already recorded and does not add a second copy of it.

### AC-06b (US-02) — domain invariant (a crash costs at most a duplicate, never a record)

**Given** a focus finishes and FocusBar crashes at the worst possible moment while saving the result
**When** the Engineer relaunches
**Then** that completed focus is present in the history — the record of a finished focus is made
durable **before** the live session is advanced past it, so an interruption between the two can only
ever produce a duplicate (which AC-06 removes), never a missing completed focus.

### AC-07 (US-05) — domain invariant (single live session, no ghosts)

**Given** an Engineer cancels their session (returning to idle) or has no session running
**When** the Engineer relaunches FocusBar
**Then** the app opens idle with no resurrected timer — at most one live snapshot is ever retained,
and a cancelled or idle state is itself persisted so a stale earlier session cannot come back.

### AC-08 (US-06) — authorization / access boundary

**Given** an Engineer has stored sessions and completed-focus history on their Mac
**When** any other app or process on the same Mac attempts to read FocusBar's session data
**Then** it cannot reach the data through FocusBar — the session data lives only inside FocusBar's
private sandbox container, is never written to a shared or user-visible location, and is never
transmitted off the device by the app. Two limits are accepted and stated openly: a process running
as the same Engineer outside the sandbox (a terminal script) can read the container, and the
container is included in the Engineer's own system backups and Mac-to-Mac migration.

### AC-09 (US-01) — cross-context (engine is the authority on restored state)

**Given** a retained live snapshot and the current wall-clock time
**When** FocusBar restores the session
**Then** the app applies exactly the state the engine's `reconcile` returns for that snapshot and
time — including recording any completed focus `reconcile` emits — and the app never recomputes,
second-guesses, or overrides that state.

### AC-09b (US-03) — cross-context edge (clock moved backward)

**Given** a retained live snapshot whose captured time is later than the current time (the system
clock moved backward, such as an automatic time correction)
**When** FocusBar restores the session
**Then** the session is preserved rather than reset or corrupted — the engine clamps elapsed to zero
and the Engineer keeps their running session (a backward clock is never treated as a reason to lose
the session).

### AC-10 (US-04) — error path (the store cannot be written)

**Given** FocusBar repeatedly cannot save the live session — the disk is full, or the volume is
read-only
**When** the Engineer next opens the popover
**Then** the timer keeps running correctly in memory, and after two consecutive failed saves the
Engineer is told plainly that this session currently cannot be saved — FocusBar never silently
presents an unsaved session as a protected one.

## 6. Non-functional requirements

| Aspect | Target | Measurement |
|---|---|---|
| Restore latency (launch → correct state visible) | ≤ 500 ms with ≥ 1000 completed sessions stored | launch-to-first-render timing test, seeded with 1000 records |
| Snapshot write latency (per transition) | ≤ 50 ms, off the UI thread | unit timing assertion |
| Write frequency while counting | 0 writes per tick; ≤ 1 write per state transition | write-count assertion in the tick-loop test |
| Durability at graceful quit | the final snapshot is durable before the process exits | quit-then-relaunch integration test asserting the last transition survived |
| Completed-session durability | 0 lost completed sessions across kill/relaunch | restore-matrix + crash-injection test suite |
| Live-session accuracy after restore | within ≤ 1 s of true elapsed (one tick cadence) | app-level restore test with an injected controllable `Clock` (not the engine's own suite) |
| Per-record storage growth | ≤ 2 KB per completed session, at a title of ≤ 200 characters | record-size assertion at the 200-character title bound |
| Focus-title length | ≤ 200 characters, enforced at input; never truncated at save | input-guard test + round-trip test on a 200-character title |

## 6.1 Security / privacy

- **Data classification:** confidential — session timing plus optional free-text focus titles reveal
  what and when the Engineer worked; personal productivity data, though single-user and on-device.
- **Personal data touched:** focus titles (optional, user-authored free text), session timestamps,
  and planned/actual/overtime durations. All new-to-persistence, all stored on-device only, none
  transmitted (N4 — no network).
- **AuthZ/AuthN impact:** none in the identity sense — the app is single-user with no login. The only
  access control is **process isolation**: the store lives inside FocusBar's App Sandbox container, so
  no other *sandboxed* app can read it, and nothing is written to a shared or user-visible path. Two
  boundaries of that control are accepted rather than claimed away (AC-08): a non-sandboxed process
  running as the same Engineer can read the container, and the container is captured by the
  Engineer's own Time Machine backups and Mac-to-Mac migration. Both are the Engineer's own data
  under the Engineer's own control, and excluding the store from backup was rejected — it would break
  the reasonable expectation that a work history survives replacing a Mac.
- **Abuse cases:**
  - Another local app tries to read the history → denied by App Sandbox container isolation; data is
    never placed in a shared location.
  - A corrupted or version-mismatched snapshot is fed back on launch → the engine's validity gate
    resets the live session to idle and the app shows the "couldn't restore" notice; no crash, no
    corrupt restore (AC-05).
  - A snapshot write fails mid-way (disk full, power loss) → atomic write means only a complete old
    or complete new file is ever read; a torn file is never applied. A *persistently* failing write
    surfaces to the Engineer after two consecutive failures rather than failing silently (AC-10).
  - A focus title contains markup-like or control characters → stored and later displayed as opaque
    plain text; it is never interpreted or executed.
- **Security review:** Required — this feature introduces the app's first persisted personal data and
  its first on-disk storage boundary.

## 7. Metrics / KPIs

> The app is offline with no telemetry (N4), so these KPIs are **verified by the test suite and a
> dogfood period**, not by production analytics — honest given the no-network constraint.

- **Restore-matrix correctness** — baseline: 0% (no persistence today; 100% of relaunches lose the
  session), target: 100% of restore-matrix scenarios pass (every `TimerState` × expired/not ×
  clock-forward / clock-backward / long-sleep), by the `v0.2.0` tag.
- **Duplicate / lost completed records** — baseline: n/a (no store), target: 0 duplicates and 0
  losses across the crash-injection test set (crash before snapshot update, crash before record
  write), by the `v0.2.0` tag.
- **Dogfood data-loss incidents** — baseline: n/a, target: 0 self-reported lost or duplicated
  sessions across **≥ 7 consecutive days of daily use** immediately before the `v0.2.0` tag, logged
  as they happen in `reports/2026-08/work-log.md` (a full dogfood month does not fit inside the month
  the feature is built in — the honest window is the last week).

## 8. Open questions

- [ ] By what durable identity does a restore recognise an already-recorded completed focus (AC-06)?
      The frozen engine mints the two ids by different rules — a live completion uses a random
      `UUID()`, while a `reconcile`-emitted completion uses `deterministicSessionID(capturedAt:planned:)`
      — so the two can never be compared directly, and `Snapshot` carries no session id to bridge
      them. Default now: make the completed-record write and the live-snapshot advance a single
      atomic unit, so the ambiguous window cannot occur; the fallback is an app-side identity stored
      alongside the record. Engine changes are excluded (§3). — owner: Tech Lead, due: before sdd:design
- [ ] Launch decodes and validates the **entire** completed-focus history just to compute the
      AC-05b damaged-records `Bool` (`SessionStore.loadHistory` on the launch path), which
      contradicts `sad.md` §7's claim that restore cost is independent of history size. Deferred
      from review 2026-08-05 (F18); revisit alongside the ≤500 ms @ 1000-records NFR measurement.
      — owner: Tech Lead, due: before `v0.2.0`
- [ ] A notice dismissal whose durable clear fails is invisible to the Engineer — the banner
      re-renders and Dismiss appears to do nothing. Deferred from review 2026-08-05 (F19); the
      likely resolution is clearing the notice in memory even when the durable write fails, so
      dismissal is at worst not durable rather than not functional. — owner: Tech Lead, due: before
      `v0.2.0`
- [ ] `AppLifecycleObserver` owns only the wake hook, while `sad.md` §5 assigns it launch,
      terminate, sleep and wake. Deferred from review 2026-08-05 (F20) — owner: Tech Lead, due:
      before `v0.2.0`. Restated round 5 (F63): launch and terminate no longer ship inline in
      `AppDelegate` as this item originally said — both moved to `AppComposition.wirePersistence`
      / `AppComposition.terminate` (round 4, R22). The open question is unchanged (decide whether
      `AppLifecycleObserver` absorbs them, or `sad.md` §5 is amended to match the shipped split
      across `AppComposition` + `AppLifecycleObserver`), only its premise needed correcting.
- [x] ~~The coordinator allocates one unstructured `Task` per tick even when the transition check
      owes no write (the early-out is decided asynchronously).~~ Deferred from review 2026-08-05
      (F21), but **already resolved** by the same round's R8: the `onStateChange` closure now
      decides `isTransition || session != nil` synchronously and allocates nothing on a no-op tick,
      so only a real transition creates a `Task` — which is by design. Closed at review round 2
      (F33), 2026-08-05; no work outstanding.
