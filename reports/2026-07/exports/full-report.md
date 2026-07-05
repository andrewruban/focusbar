# Executive Summary — 2026-07

> Milestone: **v0.0.1 — "Timer Core & Project Foundation"** · Status: FINAL

## What shipped this month

July established FocusBar's **foundation**: the complete, trust-critical **`timer-core` engine** — the headless state machine that every future surface (menu bar, notifications, worklog) builds on — plus the full **spec-driven-development (SDD) process artifacts** behind it, the **12-month roadmap + monthly-report system**, and the **spec for next month's menu-bar app**.

This is an honest **foundation milestone, not a runnable app**: the engine is production-grade and exhaustively tested, but the clickable menu-bar UI (roadmap `v0.1.0`) is the *next* increment. What exists today is real, compiles, and is verifiable entirely from git.

## The problem we solved

Engineers doing deep work are broken out of flow by timers that hard-stop at zero and log the *planned* 25/50 minutes instead of the *real* time worked. The riskiest, most trust-sensitive part of solving that is the **timer engine + wall-clock reconciliation** (never lose a session — N1). We built exactly that first, in isolation, so it could be proven correct before any UI depends on it.

## Main changes

- **`timer-core` engine** — a pure, host-driven reducer with states `idle · focus · overtime · breakRunning · paused · awaitingNext`; overtime counts *up* past zero; pause/resume; cycle sequencing (short/long breaks, auto-start chaining); and a deterministic `reconcile(snapshot, now)` for restore across relaunch and sleep/wake.
- **703 LOC of engine** driven by **82 tests / 209 assertions** (1,460 test LOC), including transition-safety, duration-integrity fuzz, and ≥12 reconcile scenarios.
- **Full SDD artifact suite** for `timer-core`: spec (20 acceptance criteria), architecture doc (Arc42 + C4), 6 runtime sequence flows, data-model, **5 feature ADRs**, public-API contract, test-plan, and a 12-task breakdown.
- **Project foundation**: 4 global stack ADRs (Swift/SwiftUI/SwiftData, SPM core + thin app, XcodeGen), architecture map, `focusbar_v1_plan.md`.
- **Roadmap + report system**: `ROADMAP.md`, `CHANGELOG.md`, the `create-monthly-report.sh` scaffold, PR template, deployment runbook stub.
- **`menu-bar-mvp` spec** — next month's app, spec'd and design-ready (5 user stories, 7 acceptance criteria, size S).

## Result

A correct, exhaustively tested engine and a complete planning + reporting substrate. The single highest-risk component (N1 reconciliation) is done and green *before* any UI is written — de-risking the whole product.

## What can be verified by hand

```bash
cd Packages/FocusCore && swift test        # 82 tests pass, headless, no UI
```
- Read `docs/features/timer-core/spec.md` (20 ACs) and trace each to a test.
- `git log --oneline` → 23 commits, TDD cadence (feat → test per slice).

## Proof-of-work artifacts

- Commit range: `04fb57c..HEAD` (23 commits) — see `14-evidence-index.md`.
- Complete patch: `diffs/full.diff` (7,099 lines) + per-area diffs; `15-patch.md`.
- Test suites: `Packages/FocusCore/Tests/` (82 `@Test`).
- SDD artifacts: `docs/features/timer-core/`, `docs/features/menu-bar-mvp/`.
- Release tag (proposed): `v0.0.1` — see `13-release-notes.md`.
# Product Goal — 2026-07

> Milestone: v0.0.1 — "Timer Core & Project Foundation"

## Business goal

Reach a **de-risked, buildable foundation** for FocusBar — a macOS focus timer for engineers whose differentiator is **overtime** (keep counting past zero) and **truthful time tracking** (planned vs. actual vs. overtime recorded separately). Prove the hardest, most trust-sensitive part (the engine + session reconciliation) correct *before* investing in UI, so the rest of the 12-month roadmap builds on solid ground.

## User problem

The launch-target **Engineer** loses flow to timers that hard-stop at zero, and can't trust a timer that silently loses an in-progress session across a quit or a sleep. Both problems live or die in the **engine**, not the UI — so the engine is where trust is won or lost.

## Expected result

- A headless, deterministic timer engine that models the full `focus → overtime → break → focus` loop with pause/resume and cycle sequencing.
- Trustworthy restore: from a snapshot + the current time, land in the correct state across relaunch and sleep/wake (never lose a session — N1).
- A repeatable engineering process (SDD) and a reporting cadence that makes every future month's work provable.

## Definition of done (this month)

- Engine compiles and all tests pass headlessly (`swift test`).
- Every one of the 20 acceptance criteria in `timer-core/spec.md` is exercised by a test.
- 100% of defined state transitions covered; 0 duration-integrity defects across the fuzz suite; ≥12 reconcile scenarios pass (KPIs in `07-testing-qa.md`).
- The next increment (menu-bar app) is spec'd to a design-ready state.

## In scope

- The `timer-core` engine: value types, state machine, tick/advance, overtime, pause/resume, cycle sequencing, reconcile, snapshot.
- Its SDD artifacts (spec, SAD, sequences, data-model, ADRs, contracts, test-plan, tasks).
- Project foundation: stack ADRs, architecture map, SPM package scaffold.
- Roadmap + monthly-report system.
- The `menu-bar-mvp` spec (planning only).

## Out of scope (deliberately deferred)

- **The runnable app / any UI** — menu bar, popover, formatting (that is `v0.1.0`, next month).
- **Persistence** — the engine emits a snapshot but writes nothing to disk (Month 2).
- Notifications, sounds, hotkeys, settings, worklog, floating widget — all later.

## Why these tasks this month

The v1 plan (§14) and the architecture map both name **the engine + wall-clock reconciliation** as the highest-risk core and the gate for the whole app's trust story. Building it first, in isolation, headlessly testable, means the riskiest thing is proven before anything expensive (UI) is built on top — the cheapest possible place to be wrong.
# Feature Overview — 2026-07

> Milestone: v0.0.1 — "Timer Core & Project Foundation"

## Delivered features

### F-1 · Headless timer engine (`timer-core`)
A pure, host-driven reducer modelling the full session loop. States: `idle`, `focus(remaining)`, `overtime(elapsed)`, `breakRunning(kind, remaining)`, `paused`, `awaitingNext(next)`. Commands: `start`, `tick`, `pause`, `resume`, `endFocus`, `finishOvertime`, `convertToBreak`, `startNext`, `cancel`, `reconcile`, `snapshot`.

### F-2 · Overtime as a first-class state
When a focus reaches zero and overtime is enabled, the engine enters a distinct `overtime` state and counts **up** from the zero-crossing until the Engineer finishes it or converts it to a break. Time past zero is captured separately, never conflated with planned time.

### F-3 · Truthful session records
Each completed focus emits a `FocusSession` with **planned / actual / overtime** as three separate, non-negative, non-overlapping durations (`actual = planned + overtime` on the overtime path; `actual < planned, overtime = 0` on an early end).

### F-4 · Pause / resume without losing time
Pause freezes the exact remaining time; resume continues from it. A paused snapshot is time-invariant on restore (elapsed wall-clock, including sleep, is ignored).

### F-5 · Cycle sequencing
The engine dictates focus → break → focus, offering a **long break** after the configured number of focuses that reached zero, and supports auto-start chaining (on) or resting in `awaitingNext` (off).

### F-6 · Deterministic reconciliation (the trust core — N1)
`reconcile(snapshot, now)` is a pure total function that restores the correct state across relaunch and sleep/wake: resumes a running focus/break with reduced remaining, lands in overtime past a passed deadline, completes+emits an overtime-off focus, and applies a validity gate (reset-to-idle on a corrupt snapshot) with a backward-clock clamp.

### F-7 · Project foundation & process
The SPM package + Swift Testing wiring, 4 global stack ADRs, the architecture map, the 12-month roadmap, and the monthly-report system.

## User stories served (from `timer-core/spec.md`)

US-01 start focus · US-02 keep working past zero · US-03 pause/resume · US-04 truthful record · US-05 recover after quit/sleep · US-06 progress the cycle · US-07 turn overtime off. All seven are covered by the 20 acceptance criteria and their tests.

## Acceptance criteria

20 ACs (AC-01…AC-20) in `docs/features/timer-core/spec.md`, each traced to a test. Coverage spans happy paths, the invalid-duration guard (AC-07), illegal-transition no-ops (AC-08), the three-duration invariant (AC-09), and the full restore matrix (AC-10/10b/11/14).

## Before / after behaviour

| | Before (start of July) | After (v0.0.1) |
|---|---|---|
| Timer logic | none | complete, tested state machine |
| Overtime | concept only | first-class state, counts up |
| Restore across quit/sleep | none | deterministic `reconcile`, ≥12 scenarios green |
| Engineering process | none | full SDD pipeline + ADRs |
| App | none | spec'd (`menu-bar-mvp`), not yet built |

## Limitations (honest scope)

The engine has **no UI and no persistence** — it is a library consumed by future features. You interact with it this month only through its tests. See `11-known-issues.md`.

## Usage example (the intended host loop)

```swift
var engine = TimerEngine(clock: SystemClock())
try engine.start(settings: settings, title: "deep-work block")   // → .focus(remaining:)
if let done = engine.tick() { store.record(done) }               // advance ≤1s while counting
store.save(engine.snapshot())                                    // persist live snapshot
if let done = engine.reconcile(store.lastSnapshot()) { store.record(done) }  // on relaunch
```
# Core (FocusCore) Changes — 2026-07

> Milestone: v0.0.1 · Module: `Packages/FocusCore` · 703 source LOC / 11 files · Swift 6, macOS 14+

The engine was built in **TDD slices**, one behaviour per commit (see `diffs/commits.txt`). This section summarises the public surface and logic; the full diff is `diffs/engine-source.diff` (763 lines).

## Value types (the domain model)

| Type | File | Role |
|---|---|---|
| `TimerState` | `Model/TimerState.swift` | Observable state enum; payloads carry live timing (`.focus(remaining:)`, `.overtime(elapsed:)`, `.breakRunning(_, remaining:)`, `.paused`, `.awaitingNext(next:)`) |
| `SegmentKind` | `Model/TimerState.swift` | `focus / shortBreak / longBreak` — the unit of latching |
| `FocusSession` | `Model/FocusSession.swift` | Emitted record: `planned / actual / overtime` (all ≥ 0), optional opaque `title` |
| `AppSettings` | `Model/AppSettings.swift` | Consumed input; 6 fields, 5 latched at segment entry, `autoStartEnabled` read live |
| `Cycle` | `Model/Cycle.swift` | Cycle position + long-break tally |
| `Snapshot` | `Model/Snapshot.swift` | Engine-owned serializable restore value (embeds latched settings + `capturedAt` + `title`) |
| `TimerError` | `Model/TimerError.swift` | The one typed error: `nonPositiveFocusDuration` |
| `Clock` | `Ports/Clock.swift` | Injected time port (`var now: Instant`) — engine never calls `Date()` |

## Business logic (`Engine/`)

- **`TimerEngine.swift` + `Transitions.swift`** — the state machine. A value `struct` with `private(set) var state`, constructor-injected `Clock`, and the command set.
- **`tick()`** — advances by `clock.now`: focus→zero enters `.overtime(0)` (if enabled) or completes (emit `FocusSession`, tally++); break→zero completes; backward-clock elapsed clamped ≥ 0.
- **Overtime terminals** — `finishOvertime` / `convertToBreak` record the session and tally++, differing only in whether they rest in `awaitingNext` or open the break immediately.
- **`endFocus`** — early end: records a partial session (`actual < planned`), does *not* count toward the tally, not an auto-start boundary.
- **`startNext`** — opens the cycle-dictated segment, re-applying the positive-duration guard on a focus open (no auto-start livelock).
- **`cancel`** — → `idle`, resets tally, discards the segment without recording.
- **`reconcile()`** — see `10-technical-decisions.md` / F-6; the trust-critical restore path.

## Validation & error handling

- **Input guard (AC-07):** a focus opened (via `start` or `startNext`) with duration ≤ 0 throws `TimerError.nonPositiveFocusDuration`; the engine stays put. Break durations + the tally threshold are trusted upstream (validation is out of scope by design).
- **Illegal transitions (AC-08, ADR-0005):** any command not valid in the current state is a **silent no-op** — no crash, no error. This is exhaustively tested (transition-safety suite).
- **Backward clock (AC-11):** elapsed clamped to ≥ 0 in both `tick` and `reconcile` — remaining never grows, overtime never shrinks.

## New / changed / removed API

- **New:** the entire `FocusCore` public surface (see `docs/features/timer-core/contracts/public-api.md`). This is the module's first release.
- **Changed / removed:** none — first release.
- **Breaking changes:** none — first release. The engine is now **frozen**; downstream features consume it without modifying it.

## Integration points

- **Consumes:** an injected `Clock` (real in the app, controllable `TestClock` in tests) and an `AppSettings` value supplied by a future settings module.
- **Emits:** `FocusSession` records + a serializable `Snapshot` for a future persistence feature to store and reload.
- No AppKit / SwiftData / network imports in core (architecture-map convention upheld).
# App (SwiftUI / Menu Bar) Changes — 2026-07

> Milestone: v0.0.1 — "Timer Core & Project Foundation"

## Summary

**No app / UI code shipped this month — by design.** July delivered the headless engine and the project foundation; the app target (`App/FocusBar/`) does not yet exist. This is the honest state: there is nothing to click yet.

What *did* happen on the app front is **planning**: the menu-bar app is now fully specified and design-ready.

## Spec'd (not yet built) — `menu-bar-mvp`

`docs/features/menu-bar-mvp/spec.md` defines next month's first user-facing surface:

- **Menu-bar title** — glyph + `mm:ss` per engine state, with overtime as a distinct signed `+mm:ss`.
- **State-aware popover** — exposes exactly the engine commands valid in the current state, so the whole `focus → overtime → break → next` loop is drivable by hand.
- **Ephemeral focus-duration picker** — quick-picks + custom minutes; also the input path that surfaces the AC-07 non-positive-duration guard in the UI.
- **Host loop** — drives the engine's `tick()` at a ≤ 1 s cadence while counting, with **0 wakeups** when idle/paused.

5 user stories, 7 acceptance criteria (all 5 coverage types), size **S**. In-memory only.

## New views / screens

None this month. Planned for `v0.1.0`: `MenuBarExtra` status item + popover (`App/FocusBar/MenuBar/`, per the architecture map).

## Controls, forms, states

None this month. The state → title/controls mapping is specified in `menu-bar-mvp/spec.md` §5 (AC-04/AC-05).

## Accessibility

None this month. The spec commits to VoiceOver + keyboard usability (N5) when the UI lands; the title scheme deliberately avoids color-only state encoding for this reason.

## UX decisions locked (for next month)

- Full-loop, state-aware controls (not a minimal 4-button set) so overtime is never a dead-end.
- Menu-bar-only agent app (no Dock icon) for the MVP — an open question pending `sdd:design`.
# Persistence (SwiftData) Changes — 2026-07

> Milestone: v0.0.1 — "Timer Core & Project Foundation"

## Summary

**No persistence code shipped this month — by design.** The `timer-core` engine is deliberately **pure and in-memory**: it holds transient session state and *emits* a serializable `Snapshot` + `FocusSession` records, but it writes nothing to disk. Storing and reloading those values is a separate feature (**Month 2 — persistence & restore**).

This separation is a deliberate architectural decision (ADR-0001 / spec §3): keeping the trust-critical reconciliation logic free of I/O is what makes it a pure, exhaustively testable function.

## New models / fields

None in a datastore. The engine did, however, define the **value types** a future SwiftData layer will store:

- `Snapshot` — the live-session restore value (embeds latched settings, `capturedAt`, `title`, cycle).
- `FocusSession` — the completed-focus record (`planned / actual / overtime`, `title`).

These are `Codable`, so the Month-2 store serializes them directly.

## Migrations (up / down)

None. `docs/features/timer-core/data-model.md` is explicitly a **value-type model with no datastore and no migrations** this month. The migration *convention* is fixed for later: SwiftData `VersionedSchema` + `SchemaMigrationPlan`, initial `SchemaV1` (architecture-map §Migrations, ADR-0003).

## Indexes / seed data / relationships

None — no datastore yet.

## ERD

N/A this month (no tables). The value-type relationships (`Snapshot` embeds `LatchedSettings` + `Cycle`) are documented in `contracts/public-api.md` §1.

## Rollback plan

N/A — nothing persisted, nothing to roll back. The engine's own defensive story (reset-to-idle on a corrupt snapshot, AC-14) is the analogue and is fully tested.

## Impact on existing data

None — there is no existing data. The first schema arrives in Month 2.
# DevOps / Infrastructure — 2026-07

> Milestone: v0.0.1 — "Timer Core & Project Foundation"

## Summary

Foundational tooling and process were established; a full release pipeline (signing, notarization, DMG) is **not yet wired** because there is no app bundle to sign yet — that lands with `v0.1.0`. What exists is honest and reproducible.

## Build & test

- **SPM package** `Packages/FocusCore` scaffolded with **Swift Testing** wiring (commit `d94bd85`).
- Core logic builds and tests headlessly: `cd Packages/FocusCore && swift test` — **82 tests pass**, no Xcode project or UI required.
- `Makefile` at the repo root provides dev entry points.

## Project generation (decided, not yet materialized)

- **XcodeGen** is the fixed convention (ADR-0004, `docs/adr/0004`): the `.xcodeproj` will be generated from a text `project.yml` and git-ignored. `project.yml` itself arrives with the app target next month.

## CI/CD pipeline

- **Not yet present.** Recommendation carried into Month 2 (`12-next-month-roadmap.md`): a GitHub Actions workflow running `swift test` on every PR, so `test-results/` and pipeline logs exist from the first app increment.

## Code signing / notarization / DMG

- **Not applicable this month** — no app bundle. The runbook is stubbed at `docs/deployment/README.md` (build → sign → notarize → DMG / App Store), ready to execute when `v0.1.0` produces a bundle.

## Environment / secrets

- None. The app is local-first, offline, sandboxed (N4) — no environment variables, no `.env`, no network config. Signing secrets (later) live in the login Keychain + CI encrypted secrets, never in the repo.

## Reporting infrastructure (new this month)

- `scripts/reports/create-monthly-report.sh` — scaffolds `reports/YYYY-MM/` (files 00–15 + work-log + evidence folders), idempotent.
- `ROADMAP.md`, `CHANGELOG.md`, `.github/PULL_REQUEST_TEMPLATE.md`.
- Evidence model is **git-diff based** (no screenshots): `diffs/` + `15-patch.md` per month.

## Deployment / rollback commands

- N/A this month. Documented for later in `docs/deployment/README.md`.

## Infrastructure limitations

- macOS 14.0+ pin (SwiftData / Observation / Swift Testing / `SMAppService`).
- App Sandbox will be on; global hotkeys (later) must use sandbox-safe event monitors.
# Testing / QA — 2026-07

> Milestone: v0.0.1 · Framework: Swift Testing (`@Test`, `#expect`) · **82 tests · 209 assertions · 1,460 test LOC**

Testing is the heart of this month — the engine is trust-critical, so it was built test-first. Full diff: `diffs/engine-tests.diff` (1,556 lines).

## Test suites (`Packages/FocusCore/Tests/FocusCoreTests/`)

| Suite | Focus |
|---|---|
| `Model/ValueTypesTests.swift` | `FocusSession`, `AppSettings`, `Cycle`, `TimerError` invariants |
| `Model/TimerStateTests.swift` | state enum + payloads |
| `Model/SnapshotTests.swift` | snapshot round-trip / `Codable` |
| `Engine/EngineSkeletonTests.swift` | init / state / snapshot / updateSettings |
| `Engine/StartCancelTests.swift` | start + cancel, input & transition guards |
| `Engine/TickTests.swift` | countdown, overtime entry, completion, break, backward clamp |
| `Engine/PauseResumeTests.swift` | pause/resume for focus and break |
| `Engine/OvertimeTerminalsTests.swift` | `finishOvertime`, `convertToBreak`, `endFocus` |
| `Engine/CycleSequencingTests.swift` | `startNext`, long/short selection, auto-start chaining |
| `Engine/ReconcileTests.swift` | restore-by-state, validity gate, emit-on-restore |
| `TransitionSafetyTests.swift` | **every command in every state** → valid state or no-op (never crashes) |
| `DurationIntegrityTests.swift` | **fuzz**: no negative / overlapping planned·actual·overtime |
| `ReconcileScenariosTests.swift` | the ≥12-scenario restore matrix (relaunch + sleep/wake) |
| `Support/` | `TestClock` (controllable time) + value `Builders` + their own tests |

## Unit tests

The bulk — one behaviour per command, asserted against a controllable `TestClock` so time is deterministic. No wall-clock flakiness.

## Property / fuzz tests

- **Duration integrity** — randomized sessions assert the three-duration invariant (AC-09) holds: all ≥ 0, non-overlapping, `actual = planned + overtime` on the overtime path.
- **Transition safety** — the full cartesian product of commands × states asserts no crash and a valid resulting state (AC-08).

## Integration tests

None yet — there is no app or datastore to integrate. The engine's "integration" surface (host loop, persistence) arrives Months 1–2 of the app and will get integration coverage then.

## Smoke tests after deployment

N/A — no deployable bundle this month.

## Regression checklist

`swift test` is the regression gate; the engine is frozen, so this suite guards against any future accidental change.

## Coverage vs KPIs (`timer-core/spec.md` §7)

| KPI | Target | Status |
|---|---|---|
| State-transition coverage | 100% of defined transitions | ✅ met (transition-safety suite) |
| Session-integrity defects | 0 across fuzz suite | ✅ 0 |
| Restore-correctness scenarios | 100% of ≥12 scenarios | ✅ met (reconcile-scenarios suite) |

## Known test gaps

- No UI / app-level tests (no app yet).
- No persistence integration tests (no store yet).
- Performance/idle-CPU (N2) is a host-drive property — verified once the host loop exists (Month 1 app).

## Test-results location

Re-run locally: `cd Packages/FocusCore && swift test`. When CI lands (Month 2), machine-readable results archive to `test-results/`.
# Security / Reliability — 2026-07

> Milestone: v0.0.1 — "Timer Core & Project Foundation"

## Posture

FocusBar is **local-first, offline, single-user, sandboxed**. There is no network, no account, no server, no PII beyond an optional opaque task title held in memory. The July surface is a pure library — the attack surface is effectively **integrity edges**, not remote threats.

## Reliability is the headline (N1 — "never lose a session")

The whole month was structured around one reliability guarantee: an in-progress session must survive quit + sleep/wake. This is realised in `reconcile` and is the most-tested code in the repo.

- **Deterministic restore** — `reconcile(snapshot, now)` is a pure total function; identical inputs → identical state (100% of runs, KPI met).
- **Restore matrix** — ≥12 scenarios (focus not-passed / passed-with-overtime / passed-overtime-off; overtime; break passed/not; paused; awaitingNext; idle) all green.
- **Never silently lose a session** — the overtime-off past-deadline restore path *emits* the completed `FocusSession` rather than dropping it (AC-10).

## Validation & guards

- **Input guard (AC-07):** non-positive focus duration → typed `TimerError.nonPositiveFocusDuration`, at every focus entry (including auto-start chaining, so a bad duration can't drive a livelock).
- **Illegal-transition safety (AC-08):** every command in every state is a valid transition or a silent no-op — exhaustively tested; the engine never crashes on any command sequence.

## Robustness / abuse cases (integrity edges)

| Edge | Handling | Test |
|---|---|---|
| Malformed / foreign snapshot on restore | validity gate → reset to `idle`, no crash | `ReconcileScenariosTests` (AC-14) |
| System clock moved backward | elapsed clamped ≥ 0; no negative remaining/overtime | `TickTests` / `ReconcileTests` (AC-11) |
| Future snapshot timestamp | **not** a reset — clamp applies, session preserved (N1 > reset) | reconcile suite (AC-14) |
| Extremely long sleep past zero | lands in valid overtime, no overflow | reconcile suite |
| Rapid / duplicate commands | guarded/idempotent via transition rules | transition-safety suite |

## Sandbox / entitlements

- **Not yet applicable** (no app bundle). App Sandbox will be enabled with the app target; global hotkeys (later) must use sandbox-safe event monitors (no Accessibility permission) — decided in the architecture map.

## Dependencies

- **Zero third-party dependencies** — the engine uses only the Swift standard library and Swift Testing. Nothing to audit, no supply-chain surface this month.

## Backup / data-reset

- N/A — nothing persisted yet. The engine's `cancel` (reset-to-idle, discard segment) and reset-to-idle-on-corrupt-snapshot are the in-engine analogues.

## Security review verdict

**N/A** — sandboxed, offline, single local user, no accounts, no PII, no network (v1 plan §9, N4). Re-evaluate when persistence (Month 2) and, later, StoreKit land.

## Known risks / future

- Extreme-sleep overtime cap is an open question (spec §8) — currently uncapped by decision.
- First real security-relevant surface is persistence (Month 2): atomic writes are the reliability requirement there.
# Code Changes (annotated git diff) — 2026-07

> Milestone: v0.0.1 · Commit range `04fb57c..HEAD` (23 commits) · **92 files, +6,545 lines**

The complete patch is in `diffs/full.diff` and embedded in `15-patch.md`. Per-area diffs accompany it. This file is the annotated walkthrough — what changed, where, and why.

## Diffs generated (`reports/2026-07/diffs/`)

| File | Lines | Scope |
|---|---|---|
| `full.diff` | 7,099 | everything (`git diff root..HEAD`) |
| `engine-source.diff` | 763 | `Packages/FocusCore/Sources` |
| `engine-tests.diff` | 1,556 | `Packages/FocusCore/Tests` |
| `timer-core-sdd.diff` | 2,868 | `docs/features/timer-core` |
| `menu-bar-mvp-spec.diff` | 155 | `docs/features/menu-bar-mvp` |
| `diffstat.txt` / `commits.txt` | — | file-level stat + dated commit list |

## Notable changes by area

### Engine source (`Packages/FocusCore/Sources/FocusCore/`)
Built in TDD slices, one commit per behaviour:
- `Model/TimerState.swift` — the state enum with timing-carrying payloads (commit `6243796`). This is the design keystone: observers switch on `state` and read timing from the payload (ADR-0002).
- `Model/FocusSession.swift`, `AppSettings.swift`, `Cycle.swift`, `TimerError.swift` — record/input/error value types (`3a9fa2c`).
- `Model/Snapshot.swift` — engine-owned restore value (`4fe2354`); later gained `capturedAt` + `title` (finding fixes in `60eb5cf`).
- `Ports/Clock.swift` — the injected time port (`c484530`).
- `Engine/TimerEngine.swift` + `Engine/Transitions.swift` — skeleton (`2a9fb65`), then start/cancel (`92eb3ad`), tick (`d6d4820`), pause/resume (`9b61f29`), overtime terminals + early end (`db520eb`), cycle sequencing (`2dcbfde`), reconcile (`c624eda`).

### Engine tests (`.../Tests/`)
Each source slice landed with its test suite in the same or adjacent commit; the KPI suites (transition safety, duration fuzz, reconcile scenarios) landed in `253800f`.

### SDD artifacts (`docs/features/timer-core/`)
The design pipeline that preceded the code: `sad.md` (Arc42 + C4, commits `7c3e5d4`→`5128677`), 6 sequence flows (`ea1c901`), `data-model.md` (`34f58af`), ADRs 0001–0005, `contracts/public-api.md`, `test-plan.md`, `tasks/`.

### Foundation & reporting (repo root + `docs/`)
`focusbar_v1_plan.md`, `docs/adr/0001–0004` (stack), `docs/architecture-map.md`, then `ROADMAP.md` + `reports/` + `scripts/reports/` + `CHANGELOG.md` (`b517590`), and the `menu-bar-mvp` spec (`2ab669b`).

## How to reproduce any hunk

```bash
command git show <hash>                       # a single slice
command git diff 04fb57c..HEAD -- <path>      # an area
less reports/2026-07/diffs/full.diff          # everything
```
# Technical Decisions (ADR-style) — 2026-07

> Milestone: v0.0.1. Nine ADRs were written this month — 4 global (stack) + 5 feature (engine). Full text: `docs/adr/` and `docs/features/timer-core/adr/`.

## Global stack ADRs (`docs/adr/`)

- **ADR-0001 — Swift + SwiftUI + SwiftData.** Native macOS, no web views (N3); SwiftData for on-device persistence.
- **ADR-0002 — SPM core packages + thin app.** Core logic in `Packages/FocusCore` (pure, testable, no AppKit/SwiftData); the app target wires it to UI. This is what let the engine be built and tested in complete isolation this month.
- **ADR-0003 — SwiftData persistence** with `VersionedSchema` migrations (convention fixed for Month 2).
- **ADR-0004 — XcodeGen** generates the `.xcodeproj` from `project.yml` (git-ignored).

## Feature ADRs (`docs/features/timer-core/adr/`)

### ADR-0001 — Host-driven pure reducer
The engine holds **no `Timer`** and schedules no wakeups; it is a pure reducer advanced by an external host loop calling `tick(now)`.
- **Why:** makes the whole engine a pure function of inputs → deterministically testable with an injected clock; the 1 s cadence + "0 wakeups when idle" become host properties.
- **Alternatives:** engine owns an internal timer (harder to test, non-deterministic).
- **Consequence:** every surface must drive the engine; the Month-1 app owns the host loop.

### ADR-0002 — Overtime as a distinct state
Overtime is its own `TimerState` case carrying `elapsed` (counting up), not a flag on `focus`.
- **Why:** overtime has no deadline and must be visibly distinct (the signature feature); a separate state makes "never conflate planned with overtime" structural, not conventional.
- **Consequence:** observers switch on the state; the menu-bar title renders overtime distinctly.

### ADR-0003 — Embed latched settings in the snapshot
The `Snapshot` embeds the 5 latched settings, so `reconcile` is a pure function of `(snapshot, now)` and never re-reads live `AppSettings`.
- **Why:** restore must be deterministic and independent of whatever settings happen to be live at relaunch.
- **Trade-off:** a slightly larger snapshot for a much simpler, purer restore contract.

### ADR-0004 — Engine owns the `Snapshot` type
The engine, not the future persistence feature, owns the serializable snapshot value type.
- **Why:** the snapshot's shape is dictated by the engine's state; ownership there prevents the persistence layer from leaking into engine semantics.
- **Consequence:** the Month-2 store serializes an engine-owned `Codable` value; no schema negotiation.

### ADR-0005 — Illegal transition = no-op; invalid input = typed error
Two distinct failure modes: a command invalid for the current state is a **silent no-op**; a non-positive focus duration is a **typed error** (`nonPositiveFocusDuration`).
- **Why:** illegal transitions are normal in a UI that only offers valid actions (no need to error); invalid *input* is a real user error that must surface.
- **Consequence:** the state-machine-safety KPI (never crash) is achievable and testable; the UI maps the one typed error to a message (Month 1, AC-07 surfacing).

## Process decision

- **Spec-driven development (SDD)** end-to-end for `timer-core` (spec → design → sequences → data-model → contracts → tasks → TDD implement → review). Chosen so the trust-critical engine had a reviewed design and a per-AC test trace before code. This month proves the process is worth its overhead for high-risk cores.
# Known Issues — 2026-07

> Milestone: v0.0.1 — "Timer Core & Project Foundation"

## Current limitations (all by design, not defects)

| # | Limitation | Priority | Resolution |
|---|---|---|---|
| L-1 | **No runnable app / UI** — the engine is a headless library; nothing to click. | High | `v0.1.0` menu-bar app (Month 1 build) |
| L-2 | **No persistence** — the engine emits a snapshot but nothing stores it; quitting loses the session. | High | Month 2 (persistence & restore) |
| L-3 | **No settings/preset UI** — the engine consumes an `AppSettings` value nobody edits yet. | Medium | Month 3 |
| L-4 | **No notifications/sounds/hotkeys/widget/worklog.** | Medium/Low | Months 4–7 per `ROADMAP.md` |
| L-5 | **No CI** — tests run locally only; no automated PR gate yet. | Medium | Month 2 (GitHub Actions) |

## Open questions carried forward (from specs)

- **Extreme-sleep overtime cap** — should overtime be capped/flagged after e.g. > 2 h past zero? Default now: no cap. (timer-core spec §8, owner PM, due after beta.)
- **Pause during overtime** — resolved: no (overtime ends via finish/convert only).
- **`menu-bar-mvp` open questions** — seconds-level demo duration? Dock-icon toggle? right-click quick actions? All defaulted, due before design/tasks (menu-bar-mvp spec §8).

## Tech debt introduced

- **Branch fragmentation** — the month's work is split across `sdd/timer-core`, `sdd/menu-bar-mvp`, and `docs/monthly-reports`; no single branch had everything until this report consolidated onto `docs/monthly-reports`. **Action:** decide a merge strategy toward `main` (see `12-next-month-roadmap.md`). Priority: medium.
- **Nothing else** — the engine is frozen, clean, zero-dependency, fully tested.

## Known bugs

**None known.** No failing tests; no reported defects. The engine is the most-tested code in the repo (82 tests / 209 assertions, KPIs met).

## Workarounds

- To exercise the engine before the app exists: `cd Packages/FocusCore && swift test`, or read the reconcile-scenario tests as executable documentation.
# Next-Month Roadmap — 2026-07 → 2026-08

> This month: v0.0.1 (engine + foundation). Next: **v0.1.0 — Menu-bar MVP** (the first runnable app).

## Planned features (v0.1.0)

Build the `menu-bar-mvp` spec that was written this month:
- Thin SwiftUI app target (`App/FocusBar/`) with `project.yml` (XcodeGen).
- `MenuBarExtra` status item — glyph + `mm:ss`, distinct signed `+mm:ss` overtime.
- State-aware popover exposing the valid engine commands (full-loop drivable).
- Host loop (`DispatchSourceTimer`) driving `tick()` at ≤ 1 s while counting, 0 wakeups idle/paused.
- Ephemeral focus-duration picker surfacing the AC-07 guard.

## Immediate next SDD steps

- `sdd:clarify menu-bar-mvp` (resolve the 3 open questions) → `sdd:design` → `sdd:tasks` → `sdd:implement` (TDD).

## Tech debt to address

- **Resolve branch fragmentation** — pick a merge path toward `main` for `sdd/timer-core`, `docs/monthly-reports`, and `sdd/menu-bar-mvp` before the app work compounds it (see `11-known-issues.md`).

## DevOps tasks

- Stand up **GitHub Actions** (`swift test` on every PR) so `test-results/` + pipeline logs exist from the first app increment.
- Add `project.yml`; verify `xcodegen generate` + `xcodebuild test` locally.

## Testing tasks

- Host-loop cadence test (injected `Clock`): ≤ 1 s while counting, stopped when not.
- Title-formatter tests (all states, overtime sign, large-duration no-overflow).
- View-model state-mapping tests (engine `state` → title + control set).
- First app-level smoke test on a clean macOS account.

## Documentation tasks

- `docs/architecture/menu-bar-app.md`; update `README.md` with build/run.
- Fill `reports/2026-08/` via `create-monthly-report.sh 2026-08`.

## Expected release

- **`v0.1.0`** — first clickable, dev-signed DMG that runs the full loop from the menu bar.

## Expected risks

- First app-target plumbing (lifecycle, DI wiring, host-loop start/stop) is fiddlier than pure logic.
- Menu-bar update cadence vs. battery (the "0 wakeups when idle" property) needs care.

## Dependencies / blockers

- None external. The engine is frozen and ready to consume; the spec is written. Only the branch-merge decision should precede heavy app coding.
# Release Notes — v0.0.1

## Version

**v0.0.1 — "Timer Core & Project Foundation"** (internal / pre-release milestone)

> Note: this is a **foundation** release — a tested engine + project substrate, not an installable app. The first runnable build is `v0.1.0` (next month). Tagging `v0.0.1` marks the engine milestone for traceability.

## Release date

2026-07-05

## Added

- **`timer-core` engine** (`FocusCore`): headless state machine — `idle · focus · overtime · breakRunning · paused · awaitingNext`; overtime counts up past zero; pause/resume; cycle sequencing (short/long breaks, auto-start chaining); early-end / finish-overtime / convert-to-break; `cancel`.
- **Deterministic `reconcile(snapshot, now)`** — restore across relaunch + sleep/wake, validity gate, backward-clock clamp, emit-on-restore (N1).
- **Value types**: `TimerState`, `SegmentKind`, `FocusSession`, `AppSettings`, `Cycle`, `Snapshot`, `TimerError`, `Clock` port.
- **82 tests / 209 assertions** incl. transition-safety, duration-integrity fuzz, ≥12 reconcile scenarios.
- **SDD artifacts** for `timer-core` (spec, SAD, sequences, data-model, 5 ADRs, public-API contract, test-plan, tasks).
- **Project foundation**: 4 stack ADRs, architecture map, `focusbar_v1_plan.md`, SPM package + Swift Testing wiring.
- **Roadmap + report system**: `ROADMAP.md`, `CHANGELOG.md`, `create-monthly-report.sh`, PR template, deployment runbook stub.
- **`menu-bar-mvp` spec** (next increment; design-ready).

## Changed

- Nothing — first milestone.

## Fixed

- Pre-release review fixes folded in: title-on-restore preserved through `reconcile`; deterministic reconcile session id (`60eb5cf`).

## Removed

- Nothing.

## Migration notes

- None — no datastore, no persisted schema yet. The migration convention (SwiftData `VersionedSchema`, `SchemaV1`) is fixed for Month 2.

## Deployment notes

- Not deployable — no app bundle. Verify locally: `cd Packages/FocusCore && swift test`.

## Rollback plan

- N/A — nothing deployed. Git revert of the range `04fb57c..HEAD` would remove the milestone if ever needed.
# Evidence Index — 2026-07

## Git

- **Branches:** `sdd/timer-core` (engine), `sdd/menu-bar-mvp` (next spec), `docs/monthly-reports` (roadmap + reports — this report lives here, and it aggregates all the above).
- **Commit range:** `04fb57c..HEAD` — **23 commits**, 2026-07-03 → 2026-07-05. Full list: `diffs/commits.txt`.
- **Release tag (proposed):** `v0.0.1` (see `13-release-notes.md`).
- **Pull requests:** none yet (solo branch work; PR template added for future increments).

## Code changes

- **Overall:** 92 files, +6,545 lines. Stat: `diffs/diffstat.txt`.
- **Engine source:** `Packages/FocusCore/Sources/` (703 LOC) → `diffs/engine-source.diff`.
- **Engine tests:** `Packages/FocusCore/Tests/` (1,460 LOC, 82 `@Test`) → `diffs/engine-tests.diff`.
- **timer-core SDD:** `docs/features/timer-core/` → `diffs/timer-core-sdd.diff`.
- **menu-bar-mvp spec:** `docs/features/menu-bar-mvp/` → `diffs/menu-bar-mvp-spec.diff`.
- **Full patch:** `diffs/full.diff` (7,099 lines) + embedded in `15-patch.md`.

## Tests

- **Unit / property / fuzz:** `Packages/FocusCore/Tests/FocusCoreTests/` — 82 tests, 209 assertions.
- **Re-run:** `cd Packages/FocusCore && swift test`.
- **KPIs met:** 100% transition coverage · 0 duration-integrity defects · ≥12 reconcile scenarios (see `07-testing-qa.md`).
- **Integration / e2e / smoke:** none this month (no app/store yet).

## Deployment

- **Environment:** none — not deployable (no app bundle).
- **Logs:** `deployment-logs/` empty this month; runbook stub at `docs/deployment/README.md`.

## Documentation

- **Product/plan:** `focusbar_v1_plan.md`, `ROADMAP.md`, `CHANGELOG.md`.
- **Architecture:** `docs/architecture-map.md`, `docs/adr/0001–0004`.
- **Feature (timer-core):** `spec.md`, `sad.md`, `data-model.md`, `test-plan.md`, `contracts/public-api.md`, `contracts/api-sync-report.md`, `adr/0001–0005`, `tasks/`, `changelog.md`, `_review/`.
- **Feature (menu-bar-mvp):** `spec.md`, `.size`.

## Additional artifacts

- **Diagrams:** C4 (Context/Container) + 6 Mermaid sequence flows are inline in `timer-core/sad.md`; `diagrams/` empty (rendered exports optional).
- **Report scaffolder:** `scripts/reports/create-monthly-report.sh`.
- **Demo video / running app:** none — foundation milestone.
# Code Patch — 2026-07

> Milestone: **v0.0.1** — the month's code changes as one patch.
> Totals: **92 files, +6,545 lines, 23 commits** (`04fb57c..HEAD`, 2026-07-03 → 07-05).

## Commits

```
7c3e5d4 2026-07-05 design: timer-core bootstrap sad.md
fee0cd1 2026-07-05 design: timer-core sad §1-§3 — intro/goals, constraints, context (C4 Context)
c751084 2026-07-05 design: timer-core sad §4-§5 — solution strategy (surface=library-sdk) + building blocks (C4 Container) + ADR-0001..0004
08828ad 2026-07-05 design: timer-core sad §6-§12 — runtime, deployment, crosscutting, ADR index, quality, risks, glossary + ADR-0005
5128677 2026-07-05 design: timer-core finalization (critic pass) — fix §3 six/five latching, resolve spec §8 OQ1, remove duplicate section stubs
ea1c901 2026-07-05 sequences: timer-core runtime flows — 6 flows (pause/resume, zero-completion, early-end/cancel, cycle, guards, defensive restore) covering all 20 ACs
34f58af 2026-07-05 data-model: timer-core (value-type model — no datastore, no migrations)
d94bd85 2026-07-05 chore(timer-core): scaffold FocusCore SwiftPM package + Swift Testing wiring
6243796 2026-07-05 feat(timer-core): observable state value types (TimerState, SegmentKind, Paused)
3a9fa2c 2026-07-05 feat(timer-core): record/input/error value types (FocusSession, AppSettings, Cycle, TimerError)
4fe2354 2026-07-05 feat(timer-core): engine-owned Snapshot value type + Instant alias
c484530 2026-07-05 feat(timer-core): Clock port + controllable TestClock + value builders
2a9fb65 2026-07-05 feat(timer-core): TimerEngine skeleton — init/state/snapshot/updateSettings + helpers
92eb3ad 2026-07-05 feat(timer-core): start + cancel commands with input & transition guards
d6d4820 2026-07-05 feat(timer-core): tick advance — countdown, overtime, completion, break, backward clamp
9b61f29 2026-07-05 feat(timer-core): pause + resume for focus and break
db520eb 2026-07-05 feat(timer-core): overtime terminals + early end (finishOvertime, convertToBreak, endFocus)
2dcbfde 2026-07-05 feat(timer-core): cycle sequencing — startNext, long/short selection, auto-start chaining
c624eda 2026-07-05 feat(timer-core): reconcile — validity gate, restore-by-state, backward clamp, emit-on-restore
253800f 2026-07-05 test(timer-core): KPI suites — transition safety, duration-integrity fuzz, reconcile scenarios
60eb5cf 2026-07-05 feat(timer-core): review fixes (title-on-restore, deterministic reconcile id) + SDD artifacts
b517590 2026-07-05 docs(reports): add 12-month roadmap + monthly report system
2ab669b 2026-07-05 docs(menu-bar-mvp): add spec + size (Month 1 / v0.1.0)
```

## Diffstat

```
 .github/PULL_REQUEST_TEMPLATE.md                   |  26 ++
 .gitignore                                         |   4 +
 CHANGELOG.md                                       |  23 +
 Makefile                                           |  27 ++
 Packages/FocusCore/Package.swift                   |  17 +
 .../Sources/FocusCore/Engine/TimerEngine.swift     | 287 +++++++++++++
 .../Sources/FocusCore/Engine/Transitions.swift     | 195 +++++++++
 .../FocusCore/Sources/FocusCore/FocusCore.swift    |   5 +
 .../Sources/FocusCore/Model/AppSettings.swift      |  66 +++
 .../FocusCore/Sources/FocusCore/Model/Cycle.swift  |  27 ++
 .../Sources/FocusCore/Model/FocusSession.swift     |  29 ++
 .../Sources/FocusCore/Model/Snapshot.swift         |  41 ++
 .../Sources/FocusCore/Model/TimerError.swift       |   6 +
 .../Sources/FocusCore/Model/TimerState.swift       |  39 ++
 .../FocusCore/Sources/FocusCore/Ports/Clock.swift  |   8 +
 .../FocusCoreTests/DurationIntegrityTests.swift    |  88 ++++
 .../Engine/CycleSequencingTests.swift              | 146 +++++++
 .../Engine/EngineSkeletonTests.swift               |  61 +++
 .../Engine/OvertimeTerminalsTests.swift            | 100 +++++
 .../FocusCoreTests/Engine/PauseResumeTests.swift   | 117 ++++++
 .../FocusCoreTests/Engine/ReconcileTests.swift     | 155 +++++++
 .../FocusCoreTests/Engine/StartCancelTests.swift   |  64 +++
 .../Tests/FocusCoreTests/Engine/TickTests.swift    | 195 +++++++++
 .../Tests/FocusCoreTests/Model/SnapshotTests.swift |  33 ++
 .../FocusCoreTests/Model/TimerStateTests.swift     |  45 ++
 .../FocusCoreTests/Model/ValueTypesTests.swift     |  94 +++++
 .../FocusCoreTests/ReconcileScenariosTests.swift   |  91 ++++
 .../Tests/FocusCoreTests/Support/Builders.swift    |  69 +++
 .../Tests/FocusCoreTests/Support/TestClock.swift   |  36 ++
 .../FocusCoreTests/Support/TestSupportTests.swift  |  56 +++
 .../FocusCoreTests/TransitionSafetyTests.swift     | 110 +++++
 ROADMAP.md                                         | 300 +++++++++++++
 docs/adr/0001-stack-swift-swiftui-swiftdata.md     |  31 ++
 .../adr/0002-module-structure-spm-core-thin-app.md |  36 ++
 docs/adr/0003-persistence-swiftdata.md             |  34 ++
 docs/adr/0004-project-generation-xcodegen.md       |  29 ++
 docs/architecture-map.md                           | 157 +++++++
 docs/deployment/README.md                          |  55 +++
 docs/features/_scaffold/tasks.json                 |  91 ++++
 docs/features/menu-bar-mvp/.size                   |   1 +
 docs/features/menu-bar-mvp/spec.md                 | 142 +++++++
 docs/features/timer-core/.size                     |   1 +
 docs/features/timer-core/CONTEXT.md                |  28 ++
 .../timer-core/_audit/data-model-2026-07-05.md     |  48 +++
 docs/features/timer-core/_review/pr-body.md        |  65 +++
 .../timer-core/_review/review-2026-07-05.md        |  84 ++++
 .../adr/0001-host-driven-pure-reducer.md           |  62 +++
 .../adr/0002-overtime-as-distinct-state.md         |  58 +++
 .../adr/0003-embed-latched-settings-in-snapshot.md |  57 +++
 .../adr/0004-engine-owns-snapshot-type.md          |  57 +++
 ...-illegal-transition-noop-invalid-input-error.md |  63 +++
 docs/features/timer-core/changelog.md              |  48 +++
 .../timer-core/contracts/api-sync-report.md        | 103 +++++
 docs/features/timer-core/contracts/public-api.md   | 373 +++++++++++++++++
 docs/features/timer-core/data-model.md             | 152 +++++++
 docs/features/timer-core/sad.md                    | 465 +++++++++++++++++++++
 docs/features/timer-core/spec.md                   | 226 ++++++++++
 docs/features/timer-core/tasks.json                | 129 ++++++
 .../timer-core/tasks/T1-state-value-types.md       |  38 ++
 .../tasks/T10-cycle-startnext-autostart.md         |  41 ++
 docs/features/timer-core/tasks/T11-reconcile.md    |  38 ++
 .../timer-core/tasks/T12-kpi-test-suites.md        |  38 ++
 .../tasks/T2-record-input-error-types.md           |  44 ++
 docs/features/timer-core/tasks/T3-snapshot-type.md |  37 ++
 .../timer-core/tasks/T4-test-clock-and-builders.md |  37 ++
 .../timer-core/tasks/T5-engine-skeleton.md         |  43 ++
 docs/features/timer-core/tasks/T6-start-cancel.md  |  36 ++
 docs/features/timer-core/tasks/T7-tick-advance.md  |  39 ++
 docs/features/timer-core/tasks/T8-pause-resume.md  |  37 ++
 .../tasks/T9-overtime-terminals-early-end.md       |  37 ++
 docs/features/timer-core/tasks/_epic.md            |  63 +++
 docs/features/timer-core/tasks/tracker.md          |  21 +
 docs/features/timer-core/test-plan.md              | 108 +++++
 focusbar_v1_plan.md                                | 268 ++++++++++++
 reports/2026-07/00-executive-summary.md            |  17 +
 reports/2026-07/01-product-goal.md                 |  17 +
 reports/2026-07/02-feature-overview.md             |  17 +
 reports/2026-07/03-core-changes.md                 |  16 +
 reports/2026-07/04-app-changes.md                  |  16 +
 reports/2026-07/05-persistence-changes.md          |  18 +
 reports/2026-07/06-devops-infrastructure.md        |  18 +
 reports/2026-07/07-testing-qa.md                   |  18 +
 reports/2026-07/08-security-reliability.md         |  17 +
 reports/2026-07/09-code-changes.md                 |  14 +
 reports/2026-07/10-technical-decisions.md          |  15 +
 reports/2026-07/11-known-issues.md                 |  16 +
 reports/2026-07/12-next-month-roadmap.md           |  18 +
 reports/2026-07/13-release-notes.md                |  19 +
 reports/2026-07/14-evidence-index.md               |  20 +
 reports/2026-07/15-patch.md                        |  28 ++
 reports/2026-07/work-log.md                        |  14 +
 scripts/reports/create-monthly-report.sh           | 167 ++++++++
 92 files changed, 6545 insertions(+)
```

## Engine source patch (production code)

The `FocusCore` engine source (`Packages/FocusCore/Sources`). Tests are in
`diffs/engine-tests.diff`; the complete patch incl. docs is `diffs/full.diff`.

```diff
diff --git a/Packages/FocusCore/Sources/FocusCore/Engine/TimerEngine.swift b/Packages/FocusCore/Sources/FocusCore/Engine/TimerEngine.swift
new file mode 100644
index 0000000..feafcc9
--- /dev/null
+++ b/Packages/FocusCore/Sources/FocusCore/Engine/TimerEngine.swift
@@ -0,0 +1,287 @@
+import Foundation
+
+/// The timer reducer (contract §2). A value `struct`: the host owns it, calls the `mutating`
+/// commands, and re-reads `state` after each. Time comes only from the injected `Clock` — the
+/// engine never calls `Date()`. Non-concurrent: the host confines all calls to one actor
+/// (contract §4), so there is no internal locking.
+public struct TimerEngine {
+
+    /// Current observable state. Reflects the last advancing call's `clock.now`. Starts `.idle`.
+    /// Public read; module-internal write (the transition helpers in `Transitions.swift` set it).
+    public internal(set) var state: TimerState
+
+    /// The snapshot schema version this engine reads/writes (v1 — exactly one version, no migration).
+    public static let currentSchemaVersion: Int = 1
+
+    /// The injected time source. Internal (not private) so the transition helpers in
+    /// `Transitions.swift` can read it.
+    let clock: any Clock
+
+    /// Live settings, seeded by `start` and replaced by `updateSettings`. `nil` until first set.
+    /// The latched-5 apply from the next segment; the live `autoStartEnabled` applies at the next
+    /// terminal boundary.
+    private(set) var liveSettings: AppSettings?
+
+    /// The current segment's latched settings (embedded into every `snapshot()`). Module-internal
+    /// write (re-latched at segment entry by the transition helpers).
+    var latched: LatchedSettings
+
+    /// Cycle position + long-break tally. Module-internal write (set by the transition helpers).
+    var cycle: Cycle
+
+    /// The current focus title, captured at focus start; immutable for the session (AC-19).
+    /// Module-internal write (released by `settleAfterFocus`).
+    var title: String?
+
+    /// The wall-clock instant the current state's timing (`remaining`/`elapsed`) was computed.
+    /// `tick` advances by `clock.now − anchoredAt`; segment entry re-anchors to `clock.now`. Moves
+    /// only forward (`max`), so a backward clock cannot manufacture elapsed time (AC-11).
+    /// Module-internal write (advanced by `tick` and re-set at segment entry).
+    var anchoredAt: Instant
+
+    public init(clock: any Clock) {
+        self.clock = clock
+        self.state = .idle
+        self.liveSettings = nil
+        self.latched = LatchedSettings(
+            focusDuration: .zero,
+            shortBreakDuration: .zero,
+            longBreakDuration: .zero,
+            focusesBeforeLongBreak: 0,
+            overtimeEnabled: false
+        )
+        self.cycle = Cycle(currentSegment: .focus, longBreakTally: 0, position: .focusPhase)
+        self.title = nil
+        self.anchoredAt = clock.now
+    }
+
+    /// State-construction initializer used by the restore path (`reconcile`, T11) and by tests to
+    /// place the engine in a specific running state. `liveSettings` starts `nil` — a restored engine
+    /// has no live `AppSettings` until the host calls `updateSettings` (ADR-0003: reconcile is pure
+    /// of `AppSettings`).
+    init(
+        clock: any Clock,
+        state: TimerState,
+        latched: LatchedSettings,
+        cycle: Cycle,
+        title: String?,
+        anchoredAt: Instant
+    ) {
+        self.clock = clock
+        self.state = state
+        self.liveSettings = nil
+        self.latched = latched
+        self.cycle = cycle
+        self.title = title
+        self.anchoredAt = anchoredAt
+    }
+
+    // MARK: Settings lifecycle
+
+    /// Deliver a live `AppSettings` change. No transition, no emit — the latched-5 take effect from
+    /// the next segment entry; the live `autoStartEnabled` at the next terminal boundary.
+    public mutating func updateSettings(_ settings: AppSettings) {
+        liveSettings = settings
+    }
+
+    // MARK: Commands
+
+    /// Begin a focus segment (AC-01/07/19). Latches the 5 settings, captures the optional title,
+    /// enters `.focus`. A silent no-op outside `.idle` (AC-08); throws on a non-positive focus
+    /// duration (AC-07).
+    public mutating func start(settings: AppSettings, title: String?) throws {
+        guard state == .idle else { return }
+        guard settings.focusDuration > .zero else { throw TimerError.nonPositiveFocusDuration }
+
+        liveSettings = settings
+        latched = makeLatched(from: settings)
+        self.title = title
+        cycle = Cycle(currentSegment: .focus, longBreakTally: cycle.longBreakTally, position: .focusPhase)
+        state = .focus(remaining: settings.focusDuration)
+        anchoredAt = clock.now
+    }
+
+    /// Advance the running segment by `clock.now` (AC-02/03/11/12). No-op in `.idle`/`.paused`/
+    /// `.awaitingNext`. Focus/break count down; overtime counts up. Emits a `FocusSession` only on
+    /// an overtime-off focus completion.
+    public mutating func tick() -> FocusSession? {
+        let elapsed = clampedElapsed(since: anchoredAt)
+        anchoredAt = max(anchoredAt, clock.now)   // forward-only: a backward clock cannot rewind it
+
+        switch state {
+        case .idle, .paused, .awaitingNext:
+            return nil
+
+        case .focus(let remaining):
+            let newRemaining = remaining - elapsed
+            if newRemaining > .zero {
+                state = .focus(remaining: newRemaining)
+                return nil
+            }
+            if latched.overtimeEnabled {
+                state = .overtime(elapsed: elapsed - remaining)   // excess past the zero-crossing (≥ 0)
+                return nil
+            }
+            return completeFocusAtZero()
+
+        case .overtime(let accrued):
+            state = .overtime(elapsed: accrued + elapsed)
+            return nil
+
+        case .breakRunning(let kind, let remaining):
+            let newRemaining = remaining - elapsed
+            if newRemaining > .zero {
+                state = .breakRunning(kind, remaining: newRemaining)
+                return nil
+            }
+            completeBreak()
+            return nil
+        }
+    }
+
+    /// Freeze the running focus/break into `.paused` (AC-06/20). Settles the un-ticked elapsed into
+    /// the frozen remaining first, so the freeze reflects the pause instant. A no-op elsewhere —
+    /// including overtime (no pause in overtime, spec §8 OQ1).
+    public mutating func pause() {
+        let elapsed = clampedElapsed(since: anchoredAt)
+        switch state {
+        case .focus(let remaining):
+            state = .paused(Paused(segment: .focus, remaining: max(.zero, remaining - elapsed)))
+        case .breakRunning(let kind, let remaining):
+            state = .paused(Paused(segment: kind, remaining: max(.zero, remaining - elapsed)))
+        default:
+            return
+        }
+        anchoredAt = max(anchoredAt, clock.now)
+    }
+
+    /// Restore the exact prior focus/break from `.paused` (AC-06/20) and re-anchor to `clock.now`,
+    /// so the paused span is excluded from the countdown. A no-op from any non-paused state (AC-08).
+    public mutating func resume() {
+        guard case .paused(let paused) = state else { return }
+        switch paused.segment {
+        case .focus:
+            state = .focus(remaining: paused.remaining)
+        case .shortBreak, .longBreak:
+            state = .breakRunning(paused.segment, remaining: paused.remaining)
+        }
+        anchoredAt = clock.now
+    }
+
+    /// End overtime and record the focus (`actual = planned + overtime`, tally++), resting in
+    /// `.awaitingNext` (AC-16). A no-op outside `.overtime`.
+    public mutating func finishOvertime() -> FocusSession? {
+        guard case .overtime(let accrued) = state else { return nil }
+        let session = recordOvertimeFocus(accrued: accrued)
+        settleFocusBoundary()
+        return session
+    }
+
+    /// End overtime, record the focus (as `finishOvertime`, tally++) and open the cycle-dictated
+    /// break **immediately**, bypassing `.awaitingNext` even with auto-start off (AC-13). A no-op
+    /// outside `.overtime`.
+    public mutating func convertToBreak() -> FocusSession? {
+        guard case .overtime(let accrued) = state else { return nil }
+        let session = recordOvertimeFocus(accrued: accrued)
+        openBreak(nextBreakKind())
+        return session
+    }
+
+    /// End a focus early (AC-17): record a partial (`actual < planned`, `overtime = 0`) **without**
+    /// counting the tally, and rest in `.awaitingNext`. Not an auto-start boundary. A no-op outside
+    /// `.focus`.
+    public mutating func endFocus() -> FocusSession? {
+        guard case .focus(let remaining) = state else { return nil }
+        let session = recordPartialFocus(remaining: remaining)
+        settleAfterFocus()
+        return session
+    }
+
+    /// Open the cycle-dictated next segment from `.awaitingNext` (AC-04/05/07). The break kind was
+    /// decided when the focus completed (stored in `awaitingNext.next`); a focus-open re-applies the
+    /// positive-duration guard and, on failure, throws and stays `.awaitingNext`. No-op elsewhere.
+    public mutating func startNext() throws {
+        guard case .awaitingNext(let next) = state else { return }
+        switch next {
+        case .focus:
+            try openFocus()
+        case .shortBreak, .longBreak:
+            openBreak(next)
+        }
+    }
+
+    /// Abandon the current segment (AC-18): back to `.idle`, reset the tally, discard without
+    /// recording (distinct from `endFocus`). A no-op when already `.idle`.
+    public mutating func cancel() {
+        guard state != .idle else { return }
+        state = .idle
+        cycle = Cycle(currentSegment: .focus, longBreakTally: 0, position: .focusPhase)
+        title = nil
+    }
+
+    /// Restore state from a snapshot + `clock.now` (AC-10/10b/11/14). A pure total function: it
+    /// **never throws**, never re-reads `AppSettings` (uses `snapshot.latched`), and never applies
+    /// auto-start chaining. An invalid snapshot resets to `.idle`; a future `capturedAt` is an AC-11
+    /// clamp, not a reset. Emits a `FocusSession` only on the overtime-off focus-expiry path.
+    public mutating func reconcile(_ snapshot: Snapshot) -> FocusSession? {
+        guard isValid(snapshot) else {
+            resetToIdle()
+            return nil
+        }
+
+        latched = snapshot.latched
+        cycle = snapshot.cycle
+        title = snapshot.title                                     // preserve the focus title across restore (AC-19)
+        let elapsed = clampedElapsed(since: snapshot.capturedAt)   // max(0, now − capturedAt), AC-11
+        anchoredAt = clock.now
+
+        switch snapshot.state {
+        case .idle, .awaitingNext, .paused:
+            state = snapshot.state                                 // resting states restore unchanged
+            return nil
+
+        case .focus(let remaining):
+            let newRemaining = remaining - elapsed
+            if newRemaining > .zero {
+                state = .focus(remaining: newRemaining)
+                return nil
+            }
+            if snapshot.latched.overtimeEnabled {
+                state = .overtime(elapsed: elapsed - remaining)
+                return nil
+            }
+            // Snapshot-deterministic id so re-reconciling the same snapshot emits an identical
+            // record — reconcile is a pure total function (§7 determinism, guards N1 duplicates).
+            let id = deterministicSessionID(capturedAt: snapshot.capturedAt, planned: snapshot.latched.focusDuration)
+            return completeFocusAtZero(id: id, boundary: false)    // emit + tally++, never chains
+
+        case .overtime(let accrued):
+            state = .overtime(elapsed: accrued + elapsed)
+            return nil
+
+        case .breakRunning(let kind, let remaining):
+            let newRemaining = remaining - elapsed
+            if newRemaining > .zero {
+                state = .breakRunning(kind, remaining: newRemaining)
+                return nil
+            }
+            cycle = Cycle(currentSegment: cycle.currentSegment, longBreakTally: cycle.longBreakTally, position: .breakPhase)
+            state = .awaitingNext(next: .focus)                    // break completes; reconcile never chains
+            return nil
+        }
+    }
+
+    // MARK: Serialization out
+
+    /// Produce a serializable snapshot of the current state, stamping `capturedAt = clock.now`.
+    public func snapshot() -> Snapshot {
+        Snapshot(
+            schemaVersion: Self.currentSchemaVersion,
+            state: state,
+            latched: latched,
+            cycle: cycle,
+            capturedAt: clock.now,
+            title: title
+        )
+    }
+}
diff --git a/Packages/FocusCore/Sources/FocusCore/Engine/Transitions.swift b/Packages/FocusCore/Sources/FocusCore/Engine/Transitions.swift
new file mode 100644
index 0000000..ed6c2ff
--- /dev/null
+++ b/Packages/FocusCore/Sources/FocusCore/Engine/Transitions.swift
@@ -0,0 +1,195 @@
+import Foundation
+
+/// Pure transition helpers shared by the engine's commands. No I/O beyond reading the injected
+/// clock; every function is a deterministic function of its inputs (ADR-0003).
+extension TimerEngine {
+
+    /// Embed the **five** latched settings from a live `AppSettings` at segment entry. The
+    /// `autoStartEnabled` flag is deliberately excluded — it is read live at each terminal
+    /// boundary, never latched.
+    func makeLatched(from settings: AppSettings) -> LatchedSettings {
+        LatchedSettings(
+            focusDuration: settings.focusDuration,
+            shortBreakDuration: settings.shortBreakDuration,
+            longBreakDuration: settings.longBreakDuration,
+            focusesBeforeLongBreak: settings.focusesBeforeLongBreak,
+            overtimeEnabled: settings.overtimeEnabled
+        )
+    }
+
+    /// A snapshot-deterministic `FocusSession.id` for the emit-on-restore path: packing the
+    /// snapshot's `capturedAt` and latched `focusDuration` into 16 bytes yields the same id for the
+    /// same snapshot, so re-`reconcile`-ing an unsettled focus snapshot cannot fabricate a second,
+    /// differently-identified record (§7 determinism / N1).
+    func deterministicSessionID(capturedAt: Instant, planned: Duration) -> UUID {
+        let words = (capturedAt.timeIntervalSince1970.bitPattern,
+                     UInt64(bitPattern: planned.components.seconds))
+        return withUnsafeBytes(of: words) { raw in
+            UUID(uuid: (raw[0], raw[1], raw[2], raw[3], raw[4], raw[5], raw[6], raw[7],
+                        raw[8], raw[9], raw[10], raw[11], raw[12], raw[13], raw[14], raw[15]))
+        }
+    }
+
+    /// Wall-clock elapsed since `capturedAt`, clamped to zero on a backward clock (AC-11).
+    func clampedElapsed(since capturedAt: Instant) -> Duration {
+        let delta = clock.now.timeIntervalSince(capturedAt)
+        return delta > 0 ? .seconds(delta) : .zero
+    }
+
+    /// The cycle-dictated next break: long once the tally has reached the latched threshold,
+    /// short otherwise (AC-04). Reads the post-increment tally.
+    func nextBreakKind() -> SegmentKind {
+        cycle.longBreakTally >= latched.focusesBeforeLongBreak ? .longBreak : .shortBreak
+    }
+
+    /// Record a full focus completion at the zero-crossing (overtime off, AC-03/09): emit a
+    /// `FocusSession` with `actual = planned`, `overtime = 0`, count the tally, and settle at the
+    /// auto-start boundary. Shared by `tick` (T7) and `reconcile`'s overtime-off focus-expiry
+    /// restore (T11 passes `boundary: false` — reconcile never chains).
+    mutating func completeFocusAtZero(id: UUID = UUID(), boundary: Bool = true) -> FocusSession {
+        let session = FocusSession(
+            id: id,
+            planned: latched.focusDuration,
+            actual: latched.focusDuration,
+            overtime: .zero,
+            title: title
+        )
+        cycle = Cycle(currentSegment: .focus, longBreakTally: cycle.longBreakTally + 1, position: .focusPhase)
+        if boundary {
+            settleFocusBoundary()
+        } else {
+            settleAfterFocus()
+        }
+        return session
+    }
+
+    /// Whether auto-start is live-on (read live at each terminal boundary; never latched).
+    var autoStartOn: Bool { liveSettings?.autoStartEnabled ?? false }
+
+    /// Rest after a focus terminal (the auto-start-off / non-boundary path): `.awaitingNext` with
+    /// the cycle-dictated next break; the focus title is released. Used by `endFocus` and reconcile.
+    mutating func settleAfterFocus() {
+        state = .awaitingNext(next: nextBreakKind())
+        title = nil
+    }
+
+    /// Settle at a focus auto-start *boundary* (tick completion, `finishOvertime`): chain into the
+    /// next break if auto-start is live-on, else rest in `.awaitingNext` (AC-15).
+    mutating func settleFocusBoundary() {
+        if autoStartOn {
+            openBreak(nextBreakKind())
+        } else {
+            settleAfterFocus()
+        }
+    }
+
+    /// Complete a break (AC-12): no emit. At this auto-start boundary, chain into the next focus if
+    /// auto-start is live-on — a non-positive focus duration refuses and rests (no livelock, AC-15).
+    mutating func completeBreak() {
+        cycle = Cycle(currentSegment: cycle.currentSegment, longBreakTally: cycle.longBreakTally, position: .breakPhase)
+        if autoStartOn {
+            do {
+                try openFocus()
+            } catch {
+                state = .awaitingNext(next: .focus)
+            }
+        } else {
+            state = .awaitingNext(next: .focus)
+        }
+    }
+
+    /// The reconcile validity gate (AC-14): the snapshot is honoured only if the schema version is
+    /// recognised, every timing duration is non-negative, and the tally is non-negative. A future
+    /// `capturedAt` is **not** checked here — that is an AC-11 clamp, not a reset.
+    func isValid(_ snapshot: Snapshot) -> Bool {
+        guard snapshot.schemaVersion == Self.currentSchemaVersion else { return false }
+        guard snapshot.cycle.longBreakTally >= 0 else { return false }
+
+        let stateDurations: [Duration]
+        switch snapshot.state {
+        case .idle, .awaitingNext:
+            stateDurations = []
+        case .focus(let remaining), .breakRunning(_, let remaining):
+            stateDurations = [remaining]
+        case .overtime(let elapsed):
+            stateDurations = [elapsed]
+        case .paused(let paused):
+            stateDurations = [paused.remaining]
+        }
+        let latchedDurations = [
+            snapshot.latched.focusDuration,
+            snapshot.latched.shortBreakDuration,
+            snapshot.latched.longBreakDuration,
+        ]
+        return (stateDurations + latchedDurations).allSatisfy { $0 >= .zero }
+    }
+
+    /// Reset to `.idle` on an invalid snapshot (AC-14) — no crash, no corrupt restore.
+    mutating func resetToIdle() {
+        state = .idle
+        cycle = Cycle(currentSegment: .focus, longBreakTally: 0, position: .focusPhase)
+        title = nil
+        anchoredAt = clock.now
+    }
+
+    /// Open a focus segment (shared by `startNext` (T10) and the auto-start break→focus chain):
+    /// re-latch the 5 from live settings and begin counting. Throws (before any mutation) on a
+    /// non-positive — or absent — live focus duration, leaving the state untouched (AC-07).
+    mutating func openFocus() throws {
+        guard let live = liveSettings, live.focusDuration > .zero else {
+            throw TimerError.nonPositiveFocusDuration
+        }
+        latched = makeLatched(from: live)
+        title = nil
+        cycle = Cycle(currentSegment: .focus, longBreakTally: cycle.longBreakTally, position: .focusPhase)
+        state = .focus(remaining: live.focusDuration)
+        anchoredAt = clock.now
+    }
+
+    /// Record an overtime terminal (AC-16/13/09): `actual = planned + overtime`, tally++. Settles
+    /// the un-ticked overtime elapsed to `clock.now` first.
+    mutating func recordOvertimeFocus(accrued: Duration) -> FocusSession {
+        let overtime = accrued + clampedElapsed(since: anchoredAt)
+        anchoredAt = max(anchoredAt, clock.now)
+        let planned = latched.focusDuration
+        let session = FocusSession(
+            id: UUID(),
+            planned: planned,
+            actual: planned + overtime,
+            overtime: overtime,
+            title: title
+        )
+        cycle = Cycle(currentSegment: .focus, longBreakTally: cycle.longBreakTally + 1, position: .focusPhase)
+        return session
+    }
+
+    /// Record an early-ended focus (AC-17/09): `actual = planned − remaining` (settled to now),
+    /// `overtime = 0`, **no** tally increment.
+    mutating func recordPartialFocus(remaining: Duration) -> FocusSession {
+        let settledRemaining = max(.zero, remaining - clampedElapsed(since: anchoredAt))
+        anchoredAt = max(anchoredAt, clock.now)
+        let planned = latched.focusDuration
+        return FocusSession(
+            id: UUID(),
+            planned: planned,
+            actual: max(.zero, planned - settledRemaining),
+            overtime: .zero,
+            title: title
+        )
+    }
+
+    /// Open a break segment (shared by `convertToBreak` (T9) and `startNext` (T10)): re-latch the 5
+    /// from live settings, size the break from the latched duration, reset the tally when opening a
+    /// long break (data-model: reset on long-break start), and begin counting.
+    mutating func openBreak(_ kind: SegmentKind) {
+        if let live = liveSettings {
+            latched = makeLatched(from: live)
+        }
+        let duration = (kind == .longBreak) ? latched.longBreakDuration : latched.shortBreakDuration
+        let tally = (kind == .longBreak) ? 0 : cycle.longBreakTally
+        cycle = Cycle(currentSegment: kind, longBreakTally: tally, position: .breakPhase)
+        state = .breakRunning(kind, remaining: duration)
+        title = nil
+        anchoredAt = clock.now
+    }
+}
diff --git a/Packages/FocusCore/Sources/FocusCore/FocusCore.swift b/Packages/FocusCore/Sources/FocusCore/FocusCore.swift
new file mode 100644
index 0000000..09b8371
--- /dev/null
+++ b/Packages/FocusCore/Sources/FocusCore/FocusCore.swift
@@ -0,0 +1,5 @@
+// FocusCore — the timer-core engine (SDD feature `timer-core`).
+//
+// A pure value-type reducer: `TimerEngine` plus the observable `TimerState`, the emitted
+// `FocusSession` record, and the serializable `Snapshot`. No persistence, UI, or I/O — the
+// host drives `tick()` and owns the observable state. See docs/features/timer-core/.
diff --git a/Packages/FocusCore/Sources/FocusCore/Model/AppSettings.swift b/Packages/FocusCore/Sources/FocusCore/Model/AppSettings.swift
new file mode 100644
index 0000000..9098926
--- /dev/null
+++ b/Packages/FocusCore/Sources/FocusCore/Model/AppSettings.swift
@@ -0,0 +1,66 @@
+import Foundation
+
+/// Input value consumed (not owned) by the engine. The engine reads six fields and **latches
+/// five** at segment entry; editing / validating / persisting `AppSettings` is out of scope
+/// (a separate settings module owns it).
+public struct AppSettings: Sendable, Equatable, Codable {
+    /// > 0 enforced at the engine's command boundary (AC-07); latched.
+    public let focusDuration: Duration
+    /// Trusted upstream; latched.
+    public let shortBreakDuration: Duration
+    /// Trusted upstream; latched.
+    public let longBreakDuration: Duration
+    /// The long-break threshold; trusted upstream; latched.
+    public let focusesBeforeLongBreak: Int
+    /// Latched.
+    public let overtimeEnabled: Bool
+    /// **Not latched** — read live at each terminal boundary (AC-10b/AC-15).
+    public let autoStartEnabled: Bool
+
+    public init(
+        focusDuration: Duration,
+        shortBreakDuration: Duration,
+        longBreakDuration: Duration,
+        focusesBeforeLongBreak: Int,
+        overtimeEnabled: Bool,
+        autoStartEnabled: Bool
+    ) {
+        self.focusDuration = focusDuration
+        self.shortBreakDuration = shortBreakDuration
+        self.longBreakDuration = longBreakDuration
+        self.focusesBeforeLongBreak = focusesBeforeLongBreak
+        self.overtimeEnabled = overtimeEnabled
+        self.autoStartEnabled = autoStartEnabled
+    }
+}
+
+/// The five settings latched at segment entry (embedded in `Snapshot`). Read once at segment
+/// entry, held for the whole segment — a mid-segment `AppSettings` change takes effect only from
+/// the next segment. The `autoStartEnabled` flag is deliberately absent (read live, never
+/// latched), so `reconcile` never consults it.
+public struct LatchedSettings: Sendable, Equatable, Codable {
+    /// > 0 (guarded at the command boundary — AC-07).
+    public let focusDuration: Duration
+    /// Trusted upstream (no validation here).
+    public let shortBreakDuration: Duration
+    /// Trusted upstream.
+    public let longBreakDuration: Duration
+    /// The long-break threshold; trusted upstream.
+    public let focusesBeforeLongBreak: Int
+    /// Read once at segment entry, held for the segment.
+    public let overtimeEnabled: Bool
+
+    public init(
+        focusDuration: Duration,
+        shortBreakDuration: Duration,
+        longBreakDuration: Duration,
+        focusesBeforeLongBreak: Int,
+        overtimeEnabled: Bool
+    ) {
+        self.focusDuration = focusDuration
+        self.shortBreakDuration = shortBreakDuration
+        self.longBreakDuration = longBreakDuration
+        self.focusesBeforeLongBreak = focusesBeforeLongBreak
+        self.overtimeEnabled = overtimeEnabled
+    }
+}
diff --git a/Packages/FocusCore/Sources/FocusCore/Model/Cycle.swift b/Packages/FocusCore/Sources/FocusCore/Model/Cycle.swift
new file mode 100644
index 0000000..c3dbd6a
--- /dev/null
+++ b/Packages/FocusCore/Sources/FocusCore/Model/Cycle.swift
@@ -0,0 +1,27 @@
+import Foundation
+
+/// Cycle position + long-break tally (embedded in `Snapshot`). Together with the latched
+/// `focusesBeforeLongBreak`, `position` + `longBreakTally` dictate whether the next break is
+/// long or short.
+public struct Cycle: Sendable, Equatable, Codable {
+    public let currentSegment: SegmentKind
+    /// ≥ 0 — counts only focuses that **reached zero**; reset to 0 on long-break start or return
+    /// to idle. Not incremented by an early-ended focus (AC-17) or a break.
+    public let longBreakTally: Int
+    public let position: CyclePosition
+
+    public init(currentSegment: SegmentKind, longBreakTally: Int, position: CyclePosition) {
+        self.currentSegment = currentSegment
+        self.longBreakTally = longBreakTally
+        self.position = position
+    }
+}
+
+/// Where in the `focus → break → focus …` sequence the cycle is (finding F2, minimal two-phase
+/// marker).
+public enum CyclePosition: Sendable, Equatable, Codable {
+    /// Current/last segment is a focus → next is a break.
+    case focusPhase
+    /// Current/last segment is a break → next is a focus.
+    case breakPhase
+}
diff --git a/Packages/FocusCore/Sources/FocusCore/Model/FocusSession.swift b/Packages/FocusCore/Sources/FocusCore/Model/FocusSession.swift
new file mode 100644
index 0000000..45114d2
--- /dev/null
+++ b/Packages/FocusCore/Sources/FocusCore/Model/FocusSession.swift
@@ -0,0 +1,29 @@
+import Foundation
+
+/// The emitted record — the only value that leaves the engine as a "record". Emitted per
+/// completed **focus** only (convert / finish-overtime / complete-at-zero / early-end); break
+/// completion emits nothing (AC-12).
+///
+/// Invariant (AC-09 / §7 KPI): the three durations are three separate, non-negative,
+/// non-overlapping values — `actual == planned + overtime` on the overtime path;
+/// `actual < planned, overtime == 0` on an early end.
+public struct FocusSession: Sendable, Equatable, Codable, Identifiable {
+    /// App-generated at focus start (repo ID convention).
+    public let id: UUID
+    /// The focus duration chosen at start (≥ 0).
+    public let planned: Duration
+    /// Real focused wall-clock, excluding paused spans (≥ 0).
+    public let actual: Duration
+    /// Only time accrued strictly after the zero-crossing (≥ 0; 0 when overtime disabled).
+    public let overtime: Duration
+    /// Optional, opaque, immutable for the session's life (AC-19).
+    public let title: String?
+
+    public init(id: UUID, planned: Duration, actual: Duration, overtime: Duration, title: String?) {
+        self.id = id
+        self.planned = planned
+        self.actual = actual
+        self.overtime = overtime
+        self.title = title
+    }
+}
diff --git a/Packages/FocusCore/Sources/FocusCore/Model/Snapshot.swift b/Packages/FocusCore/Sources/FocusCore/Model/Snapshot.swift
new file mode 100644
index 0000000..8e69a4c
--- /dev/null
+++ b/Packages/FocusCore/Sources/FocusCore/Model/Snapshot.swift
@@ -0,0 +1,41 @@
+import Foundation
+
+/// The `Clock` port's wall-clock instant — must survive sleep/relaunch, so it is a wall-clock
+/// `Date`, never a monotonic clock. Defined here because `Snapshot.capturedAt` (T3) needs it
+/// before `Ports/Clock.swift` (T4); the `Clock` protocol consumes this same alias.
+public typealias Instant = Date
+
+/// The serializable restore value, owned by the engine (ADR-0004). Input/output of
+/// `reconcile(snapshot, clock.now)` — a pure total function (ADR-0003). Embeds `latched` so
+/// `reconcile` is pure of `AppSettings`, and `cycle` so restore sequences the next break.
+public struct Snapshot: Sendable, Equatable, Codable {
+    /// == `TimerEngine.currentSchemaVersion` (1) — the validity-gate field (AC-14).
+    public let schemaVersion: Int
+    public let state: TimerState
+    public let latched: LatchedSettings
+    public let cycle: Cycle
+    /// The wall-clock instant the snapshot was taken. `reconcile` computes
+    /// `elapsed = clock.now − capturedAt` (clamped ≥ 0, AC-11); a `capturedAt` later than `now`
+    /// is an AC-11 clamp, **not** a reset (N1 > future-timestamp reset).
+    public let capturedAt: Instant
+    /// The running focus's title (AC-19). Embedded so a focus completed by `reconcile`
+    /// (overtime-off past its deadline) emits a `FocusSession` carrying the title, and a restored
+    /// running focus keeps it for its eventual record. `nil` for non-focus / untitled states.
+    public let title: String?
+
+    public init(
+        schemaVersion: Int,
+        state: TimerState,
+        latched: LatchedSettings,
+        cycle: Cycle,
+        capturedAt: Instant,
+        title: String? = nil
+    ) {
+        self.schemaVersion = schemaVersion
+        self.state = state
+        self.latched = latched
+        self.cycle = cycle
+        self.capturedAt = capturedAt
+        self.title = title
+    }
+}
diff --git a/Packages/FocusCore/Sources/FocusCore/Model/TimerError.swift b/Packages/FocusCore/Sources/FocusCore/Model/TimerError.swift
new file mode 100644
index 0000000..3d7c932
--- /dev/null
+++ b/Packages/FocusCore/Sources/FocusCore/Model/TimerError.swift
@@ -0,0 +1,6 @@
+/// The only typed error (ADR-0005). Illegal transitions are **silent no-ops** (no error); the
+/// only typed error is invalid input — a non-positive focus duration at any focus entry
+/// (`start` or `startNext`).
+public enum TimerError: Error, Sendable, Equatable {
+    case nonPositiveFocusDuration
+}
diff --git a/Packages/FocusCore/Sources/FocusCore/Model/TimerState.swift b/Packages/FocusCore/Sources/FocusCore/Model/TimerState.swift
new file mode 100644
index 0000000..dce6a3b
--- /dev/null
+++ b/Packages/FocusCore/Sources/FocusCore/Model/TimerState.swift
@@ -0,0 +1,39 @@
+import Foundation
+
+/// The observable timer state. Timing lives on the state itself (contract D2 / ADR-0002):
+/// the host switches on the case and reads the payload each `tick` — the engine holds no timer.
+public enum TimerState: Sendable, Equatable, Codable {
+    /// Nothing running.
+    case idle
+    /// A focus segment counting **down** toward zero.
+    case focus(remaining: Duration)
+    /// Past the zero-crossing, counting **up** — overtime has no deadline (ADR-0002), so it
+    /// carries `elapsed`, never `remaining`.
+    case overtime(elapsed: Duration)
+    /// A short or long break counting **down**.
+    case breakRunning(SegmentKind, remaining: Duration)
+    /// Frozen; the payload is time-invariant (never decays while paused).
+    case paused(Paused)
+    /// Resting between segments; `startNext` opens `next`.
+    case awaitingNext(next: SegmentKind)
+}
+
+/// The unit of latching — a break's long/short-ness is intrinsic to the segment.
+public enum SegmentKind: Sendable, Equatable, Codable {
+    case focus
+    case shortBreak
+    case longBreak
+}
+
+/// The frozen payload of a paused segment: what was paused, and the remaining time at the
+/// pause instant. `segment` lets `resume` restore the exact prior case (AC-06/AC-20) and lets a
+/// paused snapshot restore time-invariantly (AC-10b).
+public struct Paused: Sendable, Equatable, Codable {
+    public let segment: SegmentKind
+    public let remaining: Duration
+
+    public init(segment: SegmentKind, remaining: Duration) {
+        self.segment = segment
+        self.remaining = remaining
+    }
+}
diff --git a/Packages/FocusCore/Sources/FocusCore/Ports/Clock.swift b/Packages/FocusCore/Sources/FocusCore/Ports/Clock.swift
new file mode 100644
index 0000000..91ab3a6
--- /dev/null
+++ b/Packages/FocusCore/Sources/FocusCore/Ports/Clock.swift
@@ -0,0 +1,8 @@
+import Foundation
+
+/// The injected time port. The engine **never calls `Date()`** directly; it reads `clock.now`.
+/// The app injects a real wall-clock; tests inject a controllable one. `Instant` is wall-clock
+/// (must survive sleep/relaunch — a monotonic clock would not).
+public protocol Clock: Sendable {
+    var now: Instant { get }
+}

```

## Full patch

The complete unified diff (source + tests + SDD docs + roadmap, 7,099 lines) lives at
`reports/2026-07/diffs/full.diff`. Regenerate any slice:

```bash
command git diff 04fb57c..HEAD               # everything
command git diff 04fb57c..HEAD -- <path>      # one area
command git show <hash>                       # one commit
```
# Work Log — 2026-07

> The project began 2026-07-03; the engine + foundation landed in a concentrated build 2026-07-03 → 07-05. Logged here by phase (the calendar month is early; later weeks continue with the v0.1.0 app).

## Phase 1 — Foundation & design (2026-07-03 → 07-05)

### Done
- Authored `focusbar_v1_plan.md` (v1 product spec: 16 features, overtime differentiator, monetization, App Store readiness).
- Fixed the stack + structure: ADRs 0001–0004 (Swift/SwiftUI/SwiftData, SPM core + thin app, SwiftData migrations, XcodeGen); `docs/architecture-map.md`.
- Ran the SDD design pipeline for `timer-core`: `sad.md` (Arc42 + C4), 6 runtime sequence flows, `data-model.md`, feature ADRs 0001–0005, `contracts/public-api.md`, `test-plan.md`, task breakdown.

### Decisions
- Build the **engine first, in isolation, headlessly testable** (highest risk = trust core).
- Host-driven pure reducer (ADR-0001); overtime a distinct state (ADR-0002); snapshot embeds latched settings + engine-owned (ADR-0003/0004); illegal transition = no-op, invalid input = typed error (ADR-0005).

### Commits / PRs
- `04fb57c` … `34f58af` (initial + design + sequences + data-model).

## Phase 2 — Engine implementation, TDD (2026-07-05)

### Done
- Built `FocusCore` in TDD slices: value types → Clock port + `TestClock` → engine skeleton → start/cancel → tick/overtime/completion → pause/resume → overtime terminals + early end → cycle sequencing → reconcile.
- Added KPI suites: transition safety, duration-integrity fuzz, reconcile scenarios (≥12).
- Review fixes: title-on-restore, deterministic reconcile id.

### Problems
- Latching subtlety: 5 settings latched at segment entry vs. `autoStartEnabled` read live at each boundary — resolved in design (spec §1¶3) before coding, avoided a reconcile bug.

### Decisions
- Reconcile never re-reads live settings nor consults auto-start — pure function of `(snapshot, now)`.

### Commits / PRs
- `d94bd85` … `60eb5cf` (13 feat/test commits). Result: 82 tests green.

## Phase 3 — Roadmap, reporting & next spec (2026-07-05)

### Done
- 12-month `ROADMAP.md` (Approach B: a tagged release every month), macOS-adapted repo/reports structure, `create-monthly-report.sh`, `CHANGELOG.md`, PR template, deployment runbook.
- `menu-bar-mvp` spec (5 US, 7 AC, size S) — next month's app, design-ready.
- Assembled this report (`reports/2026-07/`) from real git evidence.

### Decisions
- Evidence model is git-diff based (no screenshots): `diffs/` + `15-patch.md` per month.
- Report this month honestly as **v0.0.1 foundation**, not the runnable v0.1.0.

### Commits / PRs
- `b517590` (roadmap/reports), `2ab669b` (menu-bar-mvp spec).
