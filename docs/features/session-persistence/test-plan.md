---
status: Draft
owner: "QA + Tech Lead"
reviewers: ["Tech Lead"]
updated_at: "2026-08-05"
feature_size: "M"
---

# Test plan — session-persistence

Every acceptance criterion below must survive quit, crash, or sleep without the Engineer losing a
session or seeing a duplicate/ghost record — this plan maps each one to the test(s) that prove it.

## Levels

| Level | Scope | Strategy (generic — no tool names) |
|---|---|---|
| Unit | Pure logic: the transition-write decision (state-case comparison), the write-failure counter, the store's atomicity/singleton-row guarantees. | In-memory, no external dependency (mocked `SessionStoring` for the coordinator; in-memory `ModelContainer` for the store). |
| Integration | The coordinator + the real store together, driven by an injected controllable clock. | An ephemeral real dependency — an in-memory `ModelContainer` per suite, never a mocked datastore. |
| E2E | A full flow — launch, a running session, quit, relaunch — exercised through the real composition root. | The flow driven through `FocusBarApp`'s real construction path (T11) against an ephemeral store. |
| Component *(UI surface — desktop-app)* | `NoticeBannerView` exercised in isolation — one of the 4 pending-notice states → rendered text + dismiss behaviour. | Render in a SwiftUI preview/host harness; assert output + the dismiss action; no full app boot. |
| E2E-through-UI | <!-- N/A: the notice-queueing chain (write → crash → relaunch → banner shown) is already proven by the Integration/E2E rows above via the real coordinator; a further pass through NSStatusItem/NSPopover via XCUITest would duplicate that coverage without adding a distinct failure mode this app's `LSUIElement` menu-bar shape can meaningfully expose. --> |
| Contract | <!-- N/A: no external interface — api stage skipped ([api-sync-report.md](./contracts/api-sync-report.md)); the only boundary is the in-process `SessionStoring` port, whose conformance is exactly what the Unit/Integration rows already verify. --> |
| Load | NFR validation — only where §6 carries a number. | The tool already in the repo's own test framework, or a standalone micro-benchmark — see NFR validation below; these are single-process timing budgets, not concurrent throughput, so no external load-generation tool applies. |

## AC coverage

| AC (spec.md §5) | Test name (intent-based) | Level | Expected outcome |
|---|---|---|---|
| AC-01 (happy — resume interrupted session) | a readable snapshot restores the exact `reconcile` result and queues the restore banner | Integration | Menu bar shows the correct current state; banner appears next popover open |
| AC-01 (banner rendering) | the restore-banner notice kind renders with its correct copy and clears on dismiss | Component | Banner text matches; dismiss durably clears it |
| AC-02 (happy — survive sleep/wake) | a wake notification realigns the session with no notice queued | Integration | Timer reflects true elapsed time; no banner appears |
| AC-03 (happy — keep every completed focus) | a focus that completes while the app is running survives quit-then-relaunch | Integration | The completed focus is present in history after relaunch |
| AC-04 (happy — completed while closed) | a focus whose planned length passed while quit is recorded exactly as `reconcile` emits it, and the app opens at the following resting state | Integration | Focus recorded once; app rests, ready for the next segment |
| AC-05 (error — unrestorable live snapshot) | an undecodable snapshot resets to idle and queues the unrestorable-state notice, history untouched | Integration | App starts idle; notice queued; every existing history row still present |
| AC-05 (notice rendering) | the unrestorable-state notice kind renders with its correct copy and clears on dismiss | Component | Notice text matches; dismiss durably clears it |
| AC-05b (error — history store damaged) | a history with one undecodable row queues the damaged-history notice while every other row still counts | Integration | Only the damaged row is excluded; notice queued; readable rows unaffected |
| AC-05b (notice rendering) | the damaged-history notice kind renders with its correct copy and clears on dismiss | Component | Notice text matches; dismiss durably clears it |
| AC-06 (domain invariant — exactly-once) | the combined append-and-advance store call is atomic; a mid-write crash never leaves an intermediate state | Unit | No partial state observable — either both writes landed or neither did |
| AC-06 (domain invariant — exactly-once, end-to-end) | restore never records the same completed focus twice | Integration | The completed focus appears in history exactly once after restore |
| AC-06b (domain invariant — crash costs a duplicate, never a record) | a crash between the record write and the snapshot advance is recoverable without data loss | Integration (crash injection) | 0 duplicates and 0 losses across both crash windows |
| AC-07 (domain invariant — single live session, no ghosts) | writing the live snapshot twice never creates a second row | Unit | Exactly one `StoredLiveSnapshot` row exists after any number of writes |
| AC-07 (domain invariant, end-to-end) | cancelling then relaunching opens idle with no resurrected timer | Integration | App opens idle; the idle state itself was durably written |
| AC-08 (authorization — access boundary) | a locally signed build's data directory resolves inside the App Sandbox container | Integration *(manual verification — not CI-automatable; `CODE_SIGNING_ALLOWED: NO` in CI means entitlements never activate there, per sad.md §10)* | Store path confirmed inside `~/Library/Containers/com.focusbar.app/` on a local signed build; captured as report evidence, not asserted by an automated CI test |
| AC-09 (cross-context — engine is the restore authority) | the app applies `reconcile`'s result verbatim, with no recomputation | Integration | Restored state matches `reconcile`'s return value exactly |
| AC-09b (cross-context — clock moved backward) | a snapshot whose captured time is later than now preserves the session instead of resetting it | Integration | Session preserved; elapsed clamps to zero, never negative |
| AC-10 (error — the store cannot be written) | the write-failure notice queues only after exactly 2 consecutive failed writes, across every write path | Unit | Notice set at failure #2, not #1; counter resets on any success; timer keeps counting in memory throughout |
| AC-10 (notice rendering) | the write-failure notice kind renders with its correct copy and clears on dismiss | Component | Notice text matches; dismiss durably clears it |

## Edge cases / error paths

- Snapshot decode succeeds but fails the engine's validity gate (schema-version mismatch) → same outcome as AC-05: reset to idle, notice queued, history untouched.
- A write failure on the **restore** path and a write failure on the **wake** path both increment the *same* consecutive-failure counter (proves AC-10 counts across every path, not just transitions) → notice queues at the 2nd failure regardless of which path it came from.
- A single failure followed by a success resets the counter to zero → a subsequent lone failure does not immediately re-trigger the notice.
- Two notices become pending in the same session (e.g. an unrestorable snapshot at launch, later a write failure) → both are shown, independently dismissible, neither clears the other.
- A focus title at exactly the 200-character bound round-trips unmodified (never truncated at save) → the stored and read-back title are byte-identical.

## Test data

- Seed strategy: the `data-model.md` fixture factories — `makeSnapshot(...)` and `makeFocusSession(...)` (`Packages/FocusData/Tests/FocusDataTests/Support/Builders.swift`), which build the **domain** values and let `SessionStore` do the row encoding, plus `makeCorruptSnapshotData()` for the AC-05 torn-file case. The engine package keeps its own same-named builders in `Packages/FocusCore/Tests/FocusCoreTests/Support/Builders.swift`. All non-PII (`"deep-work block"` title literal, fixed deterministic timestamps).
- Integration dependency: an **in-memory `ModelContainer`** (`makeTestStoreContainer()`, per `data-model.md`) — the default for every store test. SwiftData's equivalent of an ephemeral throwaway container: real `ModelContext`/`ModelContainer` machinery, zero on-disk state, torn down when the container is deallocated. The exception is the measurement suite, which uses `makeStoreContainer(at:)` against a temporary-directory sqlite file, because storage growth and write latency are meaningless in memory.
- Cleanup boundary: **per-test** — each test constructs its own container (in-memory by default, on-disk for the measurement suite), so no state crosses test runs; no explicit teardown step is needed beyond the framework's normal per-test lifecycle, and the on-disk temp directory is deliberately left in place rather than deleted (see `data-model.md`'s container-factory note).
- Crash injection (AC-06b): a `SessionStoring` test double that throws after N calls, letting a test simulate "died after the record write, before the snapshot advance" and its mirror precisely.

## NFR validation (load)

Single-process timing budgets, not concurrent throughput — no external load-generation tool applies;
these are timing assertions using the language's own benchmarking facility.

- **Snapshot write latency ≤ 50 ms, off the UI thread** (spec §6) → scenario: 100 iterations of the
  combined append-and-advance write against the in-memory store; assert p95 ≤ 50 ms. This is the T3
  spike from `tasks.json`, kept permanently as a regression guard.
- **Restore latency ≤ 500 ms with ≥ 1000 completed sessions stored** (spec §6) → scenario: seed 1000
  `StoredFocusSession` rows, then time launch-to-first-render through the real composition root
  (T11); assert ≤ 500 ms.
- **Write frequency: 0 writes per tick; ≤ 1 write per state transition** (spec §6) → scenario: drive
  60 simulated ticks within one `TimerState` case against a call-counting store double; assert 0
  calls; then one case-crossing tick; assert exactly 1 call. (A count assertion, not a timed
  benchmark — included here because it is the NFR row spec §6 pairs with the latency ones.)
- **Per-record storage growth ≤ 2 KB at a title of ≤ 200 characters** (spec §6) → scenario: insert one
  `StoredFocusSession` at the 200-character title bound into the **on-disk measurement store**
  (`StorageBudgetTests`, per `data-model.md`'s container-factory note — growth is meaningless
  in-memory); assert the row's encoded size ≤ 2 KB (already computed analytically in
  `data-model.md`; this is the executable check that keeps that arithmetic honest as the schema
  evolves — review round 21, F174).

## CI placement

- **On every PR:** Unit (transition-write decision, write-failure counter, store atomicity/singleton
  guarantees) and Component (notice-banner rendering) — fast, no I/O beyond in-memory containers.
- **On every PR, still fast enough to keep here:** Integration (restore, wake, cancel, damaged-history,
  crash-injection) — all run against in-memory `ModelContainer`s, so they stay in the app's standard
  test run alongside the existing 45 app tests, not a separate scheduled job.
- **Pre-release (before the `v0.2.0` tag), not on every PR:** the AC-08 manual signed-build check
  (cannot run in CI at all — `CODE_SIGNING_ALLOWED: NO`) and the ≥7-day dogfood window (spec §7
  KPI-3).
