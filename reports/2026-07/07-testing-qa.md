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
