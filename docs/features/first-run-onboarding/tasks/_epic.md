# Epic — first-run-onboarding

One welcome window on a first launch — Month 6 slice 3 of 4.
Spec: [spec.md](../spec.md) · Design: [sad.md](../sad.md) · ADRs: [adr/](../adr/) · Tests:
[test-plan.md](../test-plan.md) · Machine form: [tasks.json](../tasks.json) · Status: [tracker.md](./tracker.md).

No schema change (no `data-model`: the one new record is a preference key) and no contract change
(no `api`). Parallel branches: T1, T2, T3, T4 and T9 start together; T5 joins T3 and T4; the view
and window (T6, T7) and the presenter (T8) fan out from T5; everything joins at T10.

```mermaid
flowchart TD
    T3 --> T5
    T4 --> T5
    T5 --> T6
    T6 --> T7
    T1 --> T8
    T2 --> T8
    T4 --> T8
    T5 --> T8
    T7 --> T10
    T8 --> T10
    T9 --> T10
    T10 --> T11
```

Breakdown by the author under the owner's standing instruction, not an owner decision.
