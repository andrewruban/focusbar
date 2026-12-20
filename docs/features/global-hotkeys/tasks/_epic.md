# Epic — global-hotkeys

Two fixed global shortcuts (start/pause, finish) for FocusBar — Month 6 slice 2 of 4.
Spec: [spec.md](../spec.md) · Design: [sad.md](../sad.md) · ADRs: [adr/](../adr/) · Machine form:
[tasks.json](../tasks.json) · Status: [tracker.md](./tracker.md).

No schema change (no `data-model`), no contract change (no `api`). Parallel branches: T1, T2 and T7
start together; T4, T5 and T6 fan out from T1; T3 and T8 follow T2 (shared files); everything joins
at T9.

```mermaid
flowchart TD
    T2 --> T3
    T1 --> T4
    T1 --> T5
    T1 --> T6
    T2 --> T8
    T2 --> T9
    T3 --> T9
    T4 --> T9
    T5 --> T9
    T6 --> T9
    T7 --> T9
    T8 --> T9
    T9 --> T10
    T9 --> T11
    T9 --> T12
    T10 --> T12
    T11 --> T12
    T12 --> T13
```

Breakdown by the author under the owner's standing instruction, not an owner decision.
