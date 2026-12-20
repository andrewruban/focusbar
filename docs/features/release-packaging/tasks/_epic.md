# Epic — release-packaging

Release packaging that can be built and checked without the Maintainer's account — Month 6 slice 4
of 4. Spec: [spec.md](../spec.md) · Design: [sad.md](../sad.md) · ADRs: [adr/](../adr/) · Tests:
[test-plan.md](../test-plan.md) · Machine form: [tasks.json](../tasks.json) · Status:
[tracker.md](./tracker.md).

No schema change (no `data-model`: the app's stored data is untouched) and no contract change (no
`api`: the release scripts' command lines are documented in the runbook and checked by
`ReleaseDocumentsTests`). Parallel branches: T1, T2 and T9 start together; T3 and T7 follow T2; T4
joins T1 and T3; T5 and T6 fan out from T4; T8 joins T6 and T7; the documents (T10, T11) close it.

```mermaid
flowchart TD
    T2 --> T3
    T1 --> T4
    T3 --> T4
    T4 --> T5
    T4 --> T6
    T2 --> T7
    T6 --> T8
    T7 --> T8
    T5 --> T10
    T6 --> T10
    T7 --> T10
    T8 --> T10
    T9 --> T11
    T10 --> T11
```

Breakdown by the author under the owner's standing instruction, not an owner decision.
