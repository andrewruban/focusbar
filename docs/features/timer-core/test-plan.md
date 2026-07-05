---
status: Draft
owner: "QA"
reviewers: ["Implementing Engineer", "Tech Lead"]
updated_at: "2026-07-05"
feature_size: "M"
---

# Test plan — timer-core

> The headless, deterministic state machine driving `focus → overtime → break → focus`
> (plus pause/resume) over an injected `Clock`, treating overtime as a first-class state and
> reconciling the correct state from a `Snapshot` + the current time so an in-progress session
> survives relaunch and sleep/wake (N1). Pure in-memory value-type engine — `target_surfaces:
> [library-sdk]`. No datastore, no UI, no external process. This plan maps every §5 acceptance
> criterion (AC-01…AC-20, incl. AC-10b) to ≥1 named test; `implement` writes the red tests against it.

## Levels

<!-- library-sdk, pure engine: the classic "integration = throwaway DB container" and "load = rate×duration"
     levels do not apply (no owned external dependency; no numeric throughput/latency NFR) — both N/A below.
     The UI tiers (component / visual-regression / e2e-through-UI) do not apply — target_surfaces is not a UI surface. -->

| Level | Scope | Strategy (generic — no tool names) |
|---|---|---|
| Unit | A single pure transition / rule / calculation / validator on the engine — one command in one state, or one reconcile case. Includes **property-based** tests (generated inputs + a controllable `Clock`) for the invariants. | In-memory, no external dependency. Fresh engine + fresh `Clock` stub per test. |
| E2E (through the public API) | One full command sequence driven end-to-end through the engine's **public API** against the injected `Clock` stub — the entry point for a `library-sdk`. The 8 `sad.md §6` flows are the e2e candidates. | The flow exercised through the real public facade against the in-memory `Clock` stub; assert final state + every emitted `FocusSession`. |
| Contract | The library's **boundary shapes**: the public API signatures (`contracts/openapi.yaml`) and the `Snapshot` serialization shape agreed with the future *session-persistence* feature (data-model.md handoff). | Validate the engine's real emitted/serialized shapes against the agreed contract; no hand-rolled stubs. |
| Integration | <!-- N/A: the engine owns no external dependency (no store / cache / queue). Its only collaborator is an injected in-memory `Clock` stub, exercised at the unit + e2e levels. Mocking a datastore here would test nothing real. --> |
| Load | <!-- N/A: no numeric throughput / latency-under-load NFR. The §6 numeric targets (1 s cadence, ≤1 s wall-clock accuracy, 100% reconcile determinism, exhaustive state safety) are verified by property-based + host-drive + exhaustive-transition tests with an injected `Clock`; the ≤1% idle/paused CPU + 0-wakeup target is an Instruments spot-check, not a load scenario. --> |

## AC coverage

<!-- Every §5 AC → ≥1 row. Level column is authoritative — `implement` writes at that level, does not re-decide.
     Outcomes in plain words: no status numbers, no error-code strings. -->

| AC (spec.md §5) | Test name (intent-based) | Level | Expected outcome |
|---|---|---|---|
| AC-01 — start focus (happy) | starting a focus begins the countdown | unit + e2e | timer counts down from the chosen duration and is shown as an active focus session |
| AC-02 — overtime at zero (happy) | focus reaching zero enters overtime counting up | unit + e2e | moves into a distinct `overtime` state and counts upward from zero instead of stopping |
| AC-03 — overtime off (cross-context) | overtime-off focus completes at zero, records, counts to tally, rests | unit + e2e | completes at zero; emits a `FocusSession` (actual = planned, overtime = 0); counts toward the long-break tally; settles in `awaitingNext` with auto-start off, or chains per AC-15 with auto-start on |
| AC-04 — long-break tally (cross-context) | N zero-reaching focuses offer a long break | unit | after the configured count of zero-reaching focuses the next break is long; an early-ended focus does not count; the tally resets on long-break start or return to idle |
| AC-05 — manual next (happy) | focus end waits in awaitingNext when auto-start off | unit | engine rests in `awaitingNext`; the break does not begin until the Engineer issues `startNext` |
| AC-06 — pause/resume focus (happy) | pause then resume a focus keeps the exact remaining | unit + e2e | resumes from the exact remaining it had at the pause moment; no time lost or skipped |
| AC-07 — invalid duration (**error**) | non-positive focus duration is refused at every entry | unit | refuses to start, stays idle (or rests in `awaitingNext` for `startNext`/auto-start), signals a positive duration is required; no zero-length focus, no auto-start livelock |
| AC-08 — illegal transition (**authz analogue**) | resume-while-idle and start-while-running are no-ops | unit | the command is ignored and state is unchanged; only `startNext` advances the cycle from `awaitingNext` |
| AC-09 — three durations (domain invariant) | planned/actual/overtime recorded as three separate non-negative values | unit (property) | actual excludes paused spans (overtime path → actual = planned + overtime; early-end → actual < planned, overtime = 0); overtime = only time strictly after the zero-crossing; never overlapping |
| AC-10 — restore active focus (happy) | reconcile restores an active-focus snapshot correctly | unit | past deadline + overtime (from snapshot) → overtime from the zero-crossing; past + overtime-off → clamp to zero, **emit** the session, land in `awaitingNext`; not passed → resume with reduced remaining |
| AC-10b — restore paused/overtime/break/awaitingNext/idle | reconcile restores each source state correctly | unit | paused / awaitingNext / idle are time-invariant (restored unchanged); overtime resumes counting up from the original zero-crossing; expired break → completes → `awaitingNext`; live break → reduced remaining; never re-applies auto-start chaining across crossed boundaries |
| AC-11 — backward clock (**error / defensive**) | backward clock clamps elapsed to zero in tick and reconcile | unit (property) | elapsed clamped to zero in both paths; remaining never grows, overtime never shrinks; never a negative remaining or overtime |
| AC-12 — break completion | break completes at zero and emits no record | unit | no overtime entered (overtime is focus-only); lands in `awaitingNext`; emits no `FocusSession`; observers still see the state change |
| AC-13 — convert overtime to break | converting overtime opens a break now and records the focus | unit + e2e | `FocusSession` recorded; focus counts toward the tally; break is long/short per the tally; opens immediately, bypassing `awaitingNext` even when auto-start is off |
| AC-14 — validity gate (**error**) | invalid snapshot resets to idle; future timestamp does NOT reset | unit | unknown schema version / undefined state / negative or overflowing durations → reset to `idle` without crashing; a `capturedAt` later than now is preserved via the AC-11 clamp (N1 > future-timestamp reset) |
| AC-15 — auto-start ON chaining | auto-start chains straight into the next segment | unit + e2e | skips `awaitingNext` at a terminal boundary and immediately begins the next cycle segment, counting, without a command |
| AC-16 — finish overtime | finishing overtime records the focus and rests | unit | `FocusSession` recorded; focus counts toward the tally; lands in `awaitingNext` with a break as the next segment (long if the tally hit the threshold, else short) |
| AC-17 — end focus early | ending a focus early records a partial, no tally, no auto-chain | unit | `FocusSession` recorded (actual < planned, overtime = 0); does not count toward the tally; rests in `awaitingNext` even when auto-start is on |
| AC-18 — cancel / stop | cancel returns to idle, resets tally, discards unrecorded | unit | returns to `idle`; long-break tally reset to zero; current segment discarded with no `FocusSession` emitted |
| AC-19 — optional task title | task title captured at start, immutable, attached on record | unit | title captured at focus start as an opaque string, held unchanged for the session, attached to the recorded `FocusSession`; no rename command exists |
| AC-20 — pause/resume break | pause then resume a break keeps the exact remaining | unit + e2e | break resumes from the exact remaining it had at the pause moment; a paused-break snapshot restores time-invariant (AC-10b) |

## Edge cases / error paths

<!-- Each error / guard / validity AC gets its OWN dedicated row — never folded into a happy path.
     Outcomes named in plain words. -->

- **AC-07** non-positive duration via `start` → engine refuses, stays `idle`, signals a positive duration is required.
- **AC-07** non-positive resolved duration via `startNext` or auto-start chaining → engine refuses to open a zero-length focus, rests in `awaitingNext` (no instant-completion auto-start livelock).
- **AC-08** `resume` issued while `idle` → no-op, remains `idle`.
- **AC-08** `start` issued from `awaitingNext` or any active/paused state → no-op, state unchanged (only `startNext` advances the cycle).
- **AC-11** clock moves backward between two live `tick(now)` calls mid-session → elapsed clamped to zero; remaining does not grow.
- **AC-11** clock moved backward across relaunch (`capturedAt` > now) → elapsed clamped to zero, session preserved, no negative overtime.
- **AC-14** snapshot with an unrecognised `schemaVersion` → reset to `idle` without crashing.
- **AC-14** snapshot with a state not in the defined set → reset to `idle` without crashing.
- **AC-14** snapshot with a negative or overflowing duration → reset to `idle` without crashing.
- **AC-14** snapshot with a future `capturedAt` but otherwise valid → **not** reset; preserved via the AC-11 clamp.
- **Extreme long sleep past zero** (§6.1) → engine lands in a valid `overtime` state, no overflow or crash (an extreme-sleep cap is §8 OQ, not enforced in v1).
- **Rapid / duplicate commands** (§6.1, e.g. double-`start`) → guarded / idempotent; no duplicate concurrent session.

## Test data

<!-- Swift Testing value builders (data-model.md §Test fixtures), NOT migrations. No PII: title is opaque free text. -->

- **Seed strategy:** the value builders from `data-model.md §Test fixtures` —
  `makeSettings(focus:shortBreak:longBreak:threshold:overtime:autoStart:)`,
  `makeSnapshot(state:latched:cycle:schemaVersion:)` (including invalid variants for the AC-14 gate and a future-timestamp case for AC-11),
  `makeFocusSession(planned:actual:overtime:title:)` with `title` seeded as `"deep-work block"` (opaque, non-PII),
  and a **controllable `Clock` stub** that advances/reverses time deterministically for the wall-clock-accuracy and backward-clock (AC-11) property tests.
- **Integration dependency:** none — the engine owns no store; its only collaborator is the injected in-memory `Clock` stub. No throwaway container, **no mocked datastore**.
- **Cleanup boundary:** **per-test** — each test constructs a fresh engine + a fresh `Clock` stub; no shared state and no external resource to tear down (pure in-memory), so runs are independent.

## NFR validation (load)

<!-- N/A: no numeric throughput / latency-under-load NFR to load-test. -->

The §6 numeric targets are verified without a load tool:

- **Display cadence 1 s (N2)** → a host-drive test asserts the ≤ 1 s drive interval via the injected `Clock` (a host-drive precondition; the engine is a throttle-free pure reducer) — unit/e2e level.
- **Wall-clock accuracy ≤ 1 s over a full session** → property test with an injected controllable `Clock` — unit (property) level.
- **Reconciliation determinism (identical inputs → identical state, 100%)** → unit + property tests.
- **State-machine safety (every command in every state → valid state or no-op, never crashes)** → exhaustive transition tests — unit level.
- **Idle / paused ≤ 1% CPU, 0 scheduled wakeups when not counting** → an Instruments / Activity-Monitor spot-check (manual), not an automated level.

## CI placement

<!-- Advice, not pipeline config — `implement` and the repo's CI own the real wiring. -->

- **On every PR:** all **unit** tests (pure, fast), the **contract** tests (public API + `Snapshot` shape), and the **e2e** flow tests (in-process against the `Clock` stub — fast, no external deps). The whole suite is CI-cheap because nothing leaves the process.
- **On schedule / pre-release:** the long-running **property / fuzz** suites — the session-integrity KPI (0 defective records) and the ≥ 12 reconciliation scenarios incl. clock-backward and long-sleep — plus the Instruments idle/paused-CPU spot-check.
