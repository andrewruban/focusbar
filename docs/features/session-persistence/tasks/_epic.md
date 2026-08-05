# Epic — session-persistence

> **Spec:** [spec.md](../spec.md) · **Design:** [sad.md](../sad.md) · **Data model:** [data-model.md](../data-model.md) · **API:** N/A — no external interface ([api-sync-report.md](../contracts/api-sync-report.md)) · **ADRs:** [adr/](../adr/)

## Goal

Give FocusBar a durable memory. Today the app runs a full focus → overtime → break loop entirely in
RAM; this epic makes the live session and the completed-focus history survive quit, crash, and sleep
(spec §2, N1) — the roadmap's Month 2 trust gate.

## Scope

- **In:** `Packages/FocusData` (new SwiftData package), the `SessionStoring` port, the persistence
  coordinator + lifecycle hooks, App Sandbox enablement, the popover's pending-notice display, and the
  full restore-matrix + crash-injection test suite.
- **Out (spec §3):** persisting `AppSettings`/presets (Month 3); any change to `timer-core`'s
  behavior (frozen); cloud sync/backup/multi-device (never — local-first, N4); a history browser UI
  (Month 5); defending against two concurrently running instances.

## Task map

```mermaid
flowchart LR
    T1[T1 wiring — sandbox]
    T2[T2 migration — schema] --> T3[T3 infra — write-latency spike]
    T4[T4 ports — SessionStoring]
    T2 --> T5[T5 infra — SessionStore]
    T3 --> T5
    T4 --> T5
    T4 --> T6[T6 app — transition write]
    T6 --> T7[T7 app — restore + damaged history]
    T5 --> T7
    T7 --> T8[T8 app — wake realignment]
    T8 --> T9[T9 app — cancel + exit flush]
    T9 --> T10[T10 app — write-failure counting]
    T10 --> T11[T11 wiring — composition root]
    T5 --> T11
    T11 --> T12[T12 ui — notice banner]
    T11 --> T13[T13 tests — restore matrix + crash injection]
```

## Tasks

See [tracker.md](./tracker.md) for status. Machine contract: [tasks.json](../tasks.json).

| # | Task | Layer | Blocked by | DoD (short) |
|---|---|---|---|---|
| T1 | Enable App Sandbox entitlement | wiring | — | Locally signed build resolves inside the container |
| T2 | Scaffold FocusData + promote SchemaV1 | migration | — | Package builds; schema matches data-model.md |
| T3 | Spike: measure SwiftData write latency | infra | T2 | p50/p95 recorded against the ≤50ms budget |
| T4 | SessionStoring port protocol | ports | — | Compiles in FocusCore, no SwiftData import |
| T5 | SessionStore (SwiftData impl) | infra | T2, T3, T4 | AC-05/05b/06/06b/07 proven in-memory |
| T6 | Coordinator: transition-write path | app | T4 | 0 writes/tick, 1 write/transition |
| T7 | Coordinator: restore + damaged history | app | T6, T5 | AC-01/04/05/05b/09 integration-tested |
| T8 | Coordinator: wake realignment | app | T7 | Silent realignment; backward-clock clamp |
| T9 | Coordinator: cancel + exit flush | app | T8 | Single row invariant; awaited exit write |
| T10 | Coordinator: write-failure counting | app | T9 | Notice at exactly 2 consecutive failures |
| T11 | Wire into composition root | wiring | T10, T5 | Real store drives the app end-to-end |
| T12 | UI: pending-notice banner | ui | T11 | 4 notice kinds queue/clear correctly |
| T13 | Restore-matrix + crash-injection suite | tests | T11 | 100% matrix, 0 duplicates, 0 losses |

## Risks / Hard rules

- **§6 write budget (T3, gates T5):** the ≤50ms per-transition write budget was chosen for
  transactionality (ADR-0002), not measured for speed — sad.md §11's top risk. T3 must produce a real
  number before T5's implementation locks in; if it misses, the fallback reopens the identity question
  ADR-0002 closed, so escalate immediately rather than discovering it in T13.
- **Coordinator is the only path to the store** (ADR-0004, sad.md §5) — no task may add a write path
  that bypasses `SessionPersistenceCoordinator`; AC-10's failure counter depends on this holding for
  every write, including restore and wake (the exact gap the design-stage critic pass caught).
- **`timer-core` is frozen** — no task may modify `Packages/FocusCore/Sources/FocusCore/Engine/` or
  `Model/`; only `Ports/SessionStoring.swift` is new surface in that package.
- **CI cannot verify App Sandbox confinement** (`CODE_SIGNING_ALLOWED: NO`) — T1's DoD requires a
  **local** signed-build check; do not treat a green CI run as proof of AC-08.
