---
status: Draft
owner: "Tech Lead"
reviewers: ["Tech Lead", "PM"]
updated_at: "2026-07-05"
feature_size: "M"
---

# Spec — timer-core

> **Glossary:** canonical domain terms are fixed in [`CONTEXT.md`](./CONTEXT.md) `## Glossary` (`FocusSession`, `AppSettings`, overtime, `awaitingNext`, segment, cycle position, long-break tally, snapshot). (`FocusMode` is out of this feature — see §3.)
> **Reference module / docs used:** `focusbar_v1_plan.md` (§0–§12, esp. F2/F6, R1–R6, N1–N2, §11), `docs/architecture-map.md` (TimerEngine, the `Clock` port + "tested headlessly with an injected clock" convention), `docs/adr/0001–0003`.

## 1. Context

**¶1 — What we're solving.** Engineers doing deep work are broken out of flow by timers that hard-stop at zero, and their timers log the *planned* 25 or 50 minutes instead of the *real* time worked. FocusBar's answer is an overtime-aware timer that keeps counting past zero and records planned vs. actual vs. overtime as separate values (v1 plan pains #1–#2). `timer-core` is the headless engine that makes that behaviour real: the single active-session state machine that every other surface (menu bar, notifications, floating widget, stats) will observe. It is for the launch-target **Engineer** — software / platform / DevOps engineers and tech leads running deep-work sessions.

**¶2 — Why now.** This is the first feature after the greenfield scaffold (`survey`, commit `a2588bf`). The architecture map and the v1 plan §14 both name the engine + wall-clock reconciliation as the highest-risk core and the gate for the whole app's trust story (N1 — never lose a session). Nothing else — menu bar, notifications, worklog — can be built until the engine's state model and reconciliation logic exist.

**¶3 — The committed approach.** A pure, headless state-machine module in the core layer, sitting behind a time-source abstraction (never reading the wall clock directly). It is a **pure reducer driven by an external host loop**: it exposes `tick(now)` / `reconcile(snapshot, now)` / command handlers, holds no `Timer`, and schedules no wakeups of its own (the 1 s drive cadence is the host's responsibility — see §6). It reads exactly six fields from the injected `AppSettings` value — focus duration, short-break duration, long-break duration, number of focuses before a long break, the overtime on/off flag, and the auto-start on/off flag — and depends on nothing else in that value. Five of these — focus duration, both break durations, the focus-count threshold, and the overtime on/off flag — are **latched at segment entry**: read once when a segment (focus or break) starts and held for that whole segment, so a settings change mid-segment takes effect only from the next segment. The **auto-start flag is not latched** — it is read **live at each terminal boundary** (auto-start is a live-operation behaviour, AC-10b/AC-15), so toggling it mid-segment takes effect at the very next boundary. The serializable snapshot **embeds the five latched settings**, so `reconcile(snapshot, now)` stays a pure function of the snapshot and the current time — reconcile never re-reads `AppSettings` and never consults the auto-start flag (it settles only the snapshot's own segment, AC-10b). The break durations and the focus-count threshold are **trusted upstream** values — settings validation is a non-goal (§3); only the focus-start duration is guarded, at the command boundary (AC-07). Its state set is `idle`, `focus`, `overtime`, `break(short|long)`, `paused`, and `awaitingNext` — the flow is `idle → focus → overtime → break(short|long) → awaitingNext → focus …`, where `awaitingNext` is the resting state after any segment ends **while auto-start is off** (segment complete, cycle position remembered), from which the single `startNext` command begins the next segment the cycle dictates — a break after a focus, a focus after a break; the engine dictates it and there is no skip in v1. When **auto-start is on**, the engine skips `awaitingNext` at each terminal boundary and immediately begins the next cycle segment. `paused` is reachable from `focus`/`break`, and `idle` is reserved for the fresh, nothing-started engine. When a focus segment reaches zero and overtime is enabled, it transitions to a distinct `overtime` state and counts **up** from the zero-crossing until the Engineer ends it or converts it to a break. The zero boundary is reached when `remaining <= 0` (a remaining of exactly zero counts as reached), evaluated identically in `tick(now)` and `reconcile` so the live and restored paths never differ by a tick. It emits, per completed **focus** session, the planned / actual / overtime durations as three separate values, plus a serializable snapshot (which includes the long-break tally and the cycle position, so a restored session sequences the next break — long vs short — correctly; ownership of the snapshot value type is a §8 question); break-segment completion is a pure state transition that emits no such record (observers see the state change, not a session value); and it exposes a **deterministic reconciliation** — given a snapshot and the current time, compute the correct current state — used to restore across relaunch and system sleep/wake. Persistence, UI, notifications, sounds, hotkeys, and stats aggregation are explicitly **out** (see §3); they consume this engine.

**¶4 — Traceability & assumption ledger.** Derived from `focusbar_v1_plan.md` F2/F6, R1–R6, N1–N2, §11 and `docs/architecture-map.md` (TimerEngine module, the `Clock` port, constructor-injected DI, "core imports no AppKit/SwiftData"). Assumptions recorded during the interview (medium depth, streamlined — no ideation subagents):
> - **Assumption:** overtime is **on** by default (v1 plan OQ4 — the signature behaviour).
> - **Assumption:** `countOvertimeAsFocus` is a *stats-aggregation* concern (R4); the engine always records the three raw durations separately regardless of it — so it is out of this feature's decision surface.
> - **Assumption:** auto-start of breaks / next focus is **off** by default (manual) — chosen in the interview for the deep-work audience.
> - **Assumption:** on restore, the engine **lands in overtime counting from the zero-crossing** when the original focus deadline has passed and overtime is enabled — chosen in the interview.
> - **Assumption:** the engine holds transient state **in memory only** and performs no disk / datastore writes — scope decided as engine-only in the interview.

## 2. Goals

- A deterministic, headless-testable state machine that drives the full `focus → overtime → break → focus` loop (plus pause/resume) with an injected time source — the single source of truth for "what is the timer doing right now".
- Overtime as a **first-class state**: time worked past zero is captured, visibly distinct, and never conflated with planned time.
- Trustworthy session continuity: from a snapshot + the current time, the engine reconciles the correct state across relaunch and sleep/wake so an in-progress session is never silently lost (N1).

## 3. Non-goals

- **No persistence / storage** — this feature writes nothing to disk or a datastore; it emits domain values and a snapshot that a later *session-persistence* feature stores and reloads. (Keeps the trust-critical reconciliation logic pure and testable.)
- **No UI, notifications, sounds, or hotkeys** — the menu bar, popover, actionable notifications, and global hotkeys observe/command the engine but are separate features.
- **No stats, worklog, or export** — today-view rollups and Markdown copy are a downstream read-side feature; the engine only emits per-session raw durations.
- **No settings editing / preset management** — the engine *consumes* an `AppSettings` value; editing, validating, and persisting settings is out of scope.
- **No mode / preset selection** — the engine treats focus duration as a single injected value from `AppSettings`; choosing a `FocusMode` (e.g. classic vs deep) or any preset that changes durations happens upstream, not inside this engine.

## 4. User stories

### US-01: Start a focus session
**As an** Engineer
**I want** to start a focus session for my chosen duration (optionally naming what I'm working on)
**So that** I have a running countdown that anchors the deep-work block.

### US-02: Keep working past zero
**As an** Engineer
**I want** the timer to keep counting after it reaches zero instead of hard-stopping
**So that** I can stay in flow and still have my real end-time captured.

### US-03: Pause and resume without losing time
**As an** Engineer
**I want** to pause and later resume the session from exactly where I left off
**So that** an interruption doesn't corrupt or reset the session.

### US-04: See a truthful record of the session
**As an** Engineer
**I want** the finished session to record planned, actual, and overtime time separately
**So that** my worklog reflects the real work, not the planned 25/50 minutes.

### US-05: Recover my session after quitting or sleeping
**As an** Engineer
**I want** the app to restore the correct timer state after I quit it or my Mac slept
**So that** I never lose an in-progress session or land in a wrong state.

### US-06: Progress through the pomodoro cycle
**As an** Engineer
**I want** the engine to move me through focus and breaks, giving a long break after my configured number of focuses, and to wait for me to start the next segment
**So that** the rhythm matches my configured preset without auto-running ahead of me.

### US-07: Turn overtime off
**As an** Engineer
**I want** to disable overtime so the timer completes at zero
**So that** I can use a strict pomodoro rhythm when I choose to.

## 5. Acceptance criteria

<!-- Coverage-type mapping for a local, single-user, offline engine: "authorization" is realised as the
     illegal-state-transition guard (a command the Engineer is not permitted to issue in the current state);
     "cross-context" is realised as the engine's dependency on the AppSettings context supplied by another module. -->

### AC-01 (US-01) — happy path
**Given** an Engineer with a chosen focus duration and no session running
**When** they start a focus session
**Then** the timer begins counting down from that duration and is shown as an active focus session.

### AC-02 (US-02) — happy path (overtime)
**Given** an Engineer in an active focus session with overtime enabled
**When** the remaining time reaches zero
**Then** the timer moves into a distinct overtime state and begins counting upward from zero instead of stopping.

### AC-03 (US-07) — cross-context (settings dependency)
**Given** an Engineer who has disabled overtime in their settings
**When** an active focus session's remaining time reaches zero
**Then** the session completes at zero, no overtime is entered, the completed focus is **recorded and emitted** with its planned/actual/overtime durations (actual = planned, overtime = 0) and **counts toward the long-break tally** (it reached zero) — mirroring AC-10's restore path and consistent with AC-04 — and, **with auto-start off**, the engine settles into the `awaitingNext` resting state rather than counting past zero; **with auto-start on this is a terminal boundary that chains straight to the next segment per AC-15** (no `awaitingNext`).

### AC-04 (US-06) — cross-context (settings dependency)
**Given** an Engineer whose settings specify a number of focus sessions before a long break
**When** they complete that many focus sessions that each reached zero — a focus ended before reaching zero does not count toward the tally, and the tally resets to zero once a long break starts (begins) or the engine returns to idle
**Then** the next break offered is a long break rather than a short break.

### AC-05 (US-06) — happy path (manual auto-start)
**Given** an Engineer with auto-start disabled who has just ended a focus session
**When** the focus session ends
**Then** the engine waits in the `awaitingNext` state and does not begin the break until the Engineer starts it.

### AC-06 (US-03) — happy path
**Given** an Engineer in an active focus session
**When** they pause and later resume
**Then** the session resumes from exactly the remaining time it had at the moment of pausing, with no time lost or skipped.

### AC-07 (US-01) — error (invalid input)
**Given** an Engineer
**When** a focus session is started with a zero or negative duration
**Then** the engine refuses to start, the timer stays idle, and it signals that a positive duration is required. The same positive-duration guard applies to **every** focus entry — a focus opened via `startNext` or auto-start chaining with a non-positive resolved duration is likewise refused (the engine rests in `awaitingNext` rather than opening a zero-length focus), so a non-positive `AppSettings` focus duration cannot drive an auto-start livelock of instant completions.

### AC-08 (US-03) — illegal-transition guard ("authorization" analogue)
**Given** an Engineer with no active or paused session (the engine is idle)
**When** a resume command is issued
**Then** the engine ignores it and remains idle — resume is only valid for a paused session. Likewise, the `start` command (which begins a fresh focus) is valid only from `idle`: issued from `awaitingNext` or any active/paused state it is a no-op — only `startNext` advances the cycle from `awaitingNext`, since starting a focus directly would skip the dictated break (no skip in v1).

### AC-09 (US-04) — domain invariant
**Given** an Engineer who worked past zero and then ended a focus session
**When** the session is recorded
**Then** its planned, actual, and overtime durations are captured as three separate values — where **actual** is the real focused wall-clock time from start to end excluding any paused spans (so a session carried into overtime has actual = planned + overtime, and a session ended before zero has actual < planned with overtime zero) — and the overtime value equals only the time accrued strictly after the timer reached zero; wall-clock elapsed while the Mac slept is counted the same as any other elapsed time (the engine sees only elapsed time and cannot distinguish sleep from active work — an extreme-sleep cap is an open question, §8).

### AC-10 (US-05) — happy path (restore)
**Given** an Engineer who quit the app during an active focus session
**When** the app reopens and the engine reconciles against the current time
**Then** it restores the correct state — if the original end time has passed and overtime was enabled (read from the snapshot's embedded settings, not a live `AppSettings` read), it resumes in overtime counting from the zero-crossing; if the end time has passed and overtime is disabled, it clamps the remaining time to zero, records and **emits** the completed focus session, and lands in `awaitingNext` (mirroring AC-03 — reconcile emits the session so it is never lost, N1); otherwise (the end time has not passed) it resumes the countdown with the correctly reduced remaining time.

### AC-10b (US-05) — restore from paused / overtime / break snapshots
**Given** an Engineer who quit the app or whose Mac slept while the session was paused, in overtime, in a break, resting in `awaitingNext`, or idle
**When** the app reopens and the engine reconciles against the current time
**Then** it restores each source state correctly: a **paused** snapshot is time-invariant — the remaining time is frozen and the elapsed wall-clock (including any sleep) is ignored, restoring the paused session unchanged; an **overtime** snapshot resumes in overtime, still counting up from the original zero-crossing; a **break** snapshot whose deadline passed during the absence completes the break (breaks never enter overtime) and the engine waits in the `awaitingNext` state, rather than remaining in an expired break, while a **break** snapshot whose deadline has **not** passed resumes the running break with its correctly reduced remaining time (the break analogue of AC-10's not-yet-expired focus); and an **`awaitingNext` or `idle`** snapshot is likewise time-invariant — reconcile restores it unchanged (for `awaitingNext`, the remembered cycle position and tally are preserved; `idle` stays `idle`), since neither has a running countdown. In all of these, `reconcile` settles only the snapshot's own segment and lands in `awaitingNext` — it never re-applies the auto-start chaining rule across crossed boundaries (auto-start is a live-operation behaviour only), so a long sleep never fabricates segments the Engineer did not work.

### AC-11 (US-05) — error / defensive edge
**Given** any advance — a live `tick(now)` or a `reconcile` — in which the elapsed wall-clock time appears negative (for example, the system clock moved backward after a network time correction, whether between two live ticks mid-session or across a relaunch)
**When** the engine advances or reconciles
**Then** it clamps elapsed time to zero in both paths and never produces a negative remaining time or a negative overtime value — remaining never grows and overtime never shrinks from a backward clock.

### AC-12 (US-06) — break completion
**Given** an Engineer in an active break (short or long) with auto-start disabled
**When** the break's remaining time reaches zero
**Then** the break completes at zero without entering any overtime (overtime is a focus-only behaviour), and the engine waits in the `awaitingNext` state until the Engineer starts the next focus. Completing a break is a pure state transition — it emits no session record (only focus sessions produce a recorded value); observers still see the state change.

### AC-13 (US-06) — convert overtime to a break
**Given** an Engineer in an overtime state
**When** they convert the overtime into a break
**Then** the current focus session is recorded with its planned, actual, and overtime durations (the same recording as ending it), that focus counts toward the long-break tally (it reached zero), and the break that opens is a long break if the tally has reached the configured number or a short break otherwise. Convert is an explicit *start-a-break-now* command, so the break **opens immediately, bypassing `awaitingNext` even when auto-start is off** (distinct from finishing overtime, AC-16, which rests in `awaitingNext`).

### AC-14 (US-05) — snapshot validity gate (reset vs recover)
**Given** a snapshot presented for restore
**When** the engine reconciles
**Then** it treats the snapshot as valid only if its schema version equals the current version (v1 recognises exactly one version — there is no migration, since no earlier snapshot format exists yet), its state is one of the defined states, and its recorded durations are non-negative and structurally sane (representable — within the snapshot serialization types' own range — and not overflowing; there is no product cap on magnitude, consistent with the no-cap decision, so the representability bound is fixed by the snapshot value-type ownership decision in §8); a snapshot whose timestamp is later than the current time (the clock moved backward while the app was closed) is **not** rejected on that basis — the backward-skew clamp of AC-11 applies and the session is preserved (N1 takes precedence over a future-timestamp reset); if any of the remaining checks fails, the engine resets to idle without crashing and without restoring a corrupt session.

### AC-15 (US-06) — auto-start ON chaining
**Given** an Engineer with auto-start enabled
**When** a segment reaches its terminal boundary (a focus completes at zero with overtime off, an overtime is finished, or a break completes)
**Then** the engine skips the `awaitingNext` resting state and immediately begins the next segment the cycle dictates, counting straight away, without waiting for a command.

### AC-16 (US-02) — finish overtime (without converting)
**Given** an Engineer in an overtime state
**When** they finish the overtime — ending it without converting it to a break
**Then** the focus session is recorded with its planned, actual, and overtime durations, that focus counts toward the long-break tally (it reached zero), and — with auto-start off — the engine waits in `awaitingNext` with a break as the next segment (a long break if the tally has reached the configured number, otherwise a short break).

### AC-17 (US-06) — ending a focus early
**Given** an Engineer in an active focus session before it reaches zero
**When** they end the focus early
**Then** the session is recorded (planned, actual < planned, overtime zero), it does not count toward the long-break tally, and the engine waits in `awaitingNext` with a break as the next segment — an early end is a manual interruption, not a natural completion, so it is **not** an auto-start chaining boundary: it rests in `awaitingNext` even when auto-start is on.

### AC-18 (US-03) — cancel / stop the timer
**Given** an Engineer with an active, paused, or `awaitingNext` session
**When** they cancel — stopping the timer entirely
**Then** the engine returns to `idle`, resets the long-break tally to zero, and discards the current segment **without recording it** (this is distinct from ending a focus early, which records the partial session) — `idle` is thus reachable at runtime, which is the return-to-idle reset trigger AC-04 refers to.

### AC-19 (US-01) — optional task title
**Given** an Engineer starting a focus (via `start`, or a `startNext` that opens a focus)
**When** they supply an optional task title / note
**Then** the title is captured **at focus start** as an opaque string, held unchanged for that whole session, and attached to the recorded session value when the focus is recorded — the engine exposes **no** command to rename a running focus (the title is immutable for the session's life).

### AC-20 (US-03) — pause during a break
**Given** an Engineer in an active break (short or long)
**When** they pause and later resume
**Then** the break resumes from exactly the remaining time it had at the moment of pausing, with no time lost — pause/resume behaves identically to a focus pause (AC-06), and a paused-break snapshot restores per AC-10b's time-invariant paused rule.

## 6. Non-functional requirements

| Aspect | Target | Measurement |
|---|---|---|
| Display cadence | active-timer state advances at a 1 s cadence (N2) — driven by the host loop; the engine is a throttle-free pure reducer holding no last-emitted-second state | host-drive test asserts the ≤ 1 s drive interval via the injected `Clock`; the ≤ 1 emitted tick/second bound is a host-drive precondition, not enforced inside the engine |
| Wall-clock accuracy | reported remaining/elapsed within ≤ 1 s of true wall-clock over a full session | property test with an injected controllable `Clock` |
| Reconciliation determinism | `reconcile(snapshot, now)` is a pure total function: identical inputs → identical state, 100% of runs | unit + property tests |
| Idle / paused cost | ≤ 1% CPU on an Apple-silicon Mac while idle or paused; 0 scheduled tick wakeups when not counting | Instruments / Activity Monitor spot-check |
| State-machine safety | every command in every state yields either a valid new state or a no-op; the engine never crashes on any command in any state | exhaustive transition tests |

> **Execution model:** the engine schedules no wakeups of its own — it is a pure reducer advanced by an external host loop (§1 ¶3). The 1 s cadence and the «0 scheduled tick wakeups when not counting» targets are therefore properties of that host drive, each verified through an injected controllable `Clock`. The «≤ 1 emitted tick/second» target is likewise a host-drive precondition: the engine returns updated state on every `tick(now)` the host calls and holds no last-emitted-second state; driving at ≤ 1 Hz is the host's responsibility.

## 6.1 Security / privacy

- **Data classification:** internal / on-device only. The engine holds transient session state in memory; no data leaves the process (N4 — no network in v1).
- **Personal data touched:** none. Optional free-text task title / note pass through as opaque strings attached to the session value; they are never transmitted and are not treated as classified PII.
- **AuthZ/AuthN impact:** none — single local user, no accounts, no permission model.
- **Robustness / abuse cases** (no remote attacker in a sandboxed offline app — these are integrity edges):
  - Malformed or foreign snapshot on restore → the engine applies a validity gate (schema-version recognised, state is one of the defined states, durations non-negative and within bounds, timestamp not in the future) and, on any failure, resets to idle without crashing or losing the app (see AC-14).
  - System clock moved backward (time correction / sleep) → elapsed clamped to ≥ 0; no negative durations (AC-11).
  - Extremely long sleep past zero → the engine still lands in a valid overtime state without overflow or crash (capping is an open question, §8).
  - Rapid or duplicate commands (e.g. double-start) → guarded/idempotent; no duplicate concurrent sessions.
- **Security review:** N/A — sandboxed, offline, single local user, no accounts, no PII, no network (v1 plan §9 App Sandbox, N4).

## 7. Metrics / KPIs

- **State-machine transition coverage** — baseline: 0, target: 100% of defined state transitions exercised by tests before the feature is marked done.
- **Session-integrity defects** — baseline: 0 known, target: 0 recorded sessions with negative or overlapping planned/actual/overtime durations across the property/fuzz suite, held at 0 through v1.
- **Restore-correctness scenarios** — baseline: 0, target: 100% of the relaunch + sleep/wake reconciliation scenarios pass (≥ 12 cases incl. clock-backward and long-sleep), before the feature is marked done.

## 8. Open questions

- [ ] Can the Engineer pause *during* overtime, or is overtime endable only via Finish / convert-to-break? Default now: no pause in overtime. — owner: Tech Lead, due: before `sdd:design`
- [ ] Should overtime be capped or flagged after an extreme sleep (e.g. > 2 h past zero) even though we "land in overtime"? Default now: no cap in v1. — owner: PM, due: after beta (V3 retention signal)
- [ ] Does the engine own the serializable session-snapshot value type (consumed by the later persistence feature), or does the persistence feature define it? Default now: the engine owns it. — owner: Architect, due: before the session-persistence feature
- [ ] Ship with overtime on by default? Default now: yes (signature behaviour, v1 plan OQ4). — owner: PM, due: before `sdd:tasks`
