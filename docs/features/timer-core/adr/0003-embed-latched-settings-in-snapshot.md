---
status: Accepted
owner: "Architect"
reviewers: ["Tech Lead"]
updated_at: "2026-07-05"
feature_size: "M"
ticket: "timer-core"
---

# 0003 — Embed the latched settings in the snapshot; reconcile is pure of AppSettings

- **Status:** Accepted
- **Date:** 2026-07-05
- **Deciders:** Architect + author (Socratic walk)

## Context

The engine restores an in-progress session from a snapshot + the current time across relaunch and
sleep/wake (N1). Whether `reconcile` re-reads the live `AppSettings` or reads settings captured in
the snapshot determines whether restore is deterministic when settings changed between sessions.

## Decision drivers

- Reconciliation determinism (spec §6): `reconcile(snapshot, now)` is a pure total function — identical inputs → identical state, 100% of runs.
- Never lose / never corrupt a session (N1): restore must not depend on mutable external state.
- AC-10 / AC-10b: reconcile reads the overtime flag from the snapshot's embedded settings, not a live read.

## Considered options

1. **Embed the five latched settings in the snapshot** — reconcile is a pure function of snapshot + now.
2. **Reconcile re-reads live `AppSettings`** — a smaller snapshot, but restore depends on current settings.

## Decision outcome

**Chosen:** Option 1 (embed latched settings). Embedding the five latched values (focus duration,
both break durations, focus-count threshold, overtime flag) makes `reconcile` pure and total, so a
settings change between sessions cannot alter how a mid-flight session restores. The auto-start flag
is deliberately **not** latched — it is a live-operation behaviour read at each terminal boundary,
and reconcile never consults it (AC-10b), so a long sleep never fabricates segments.

## Consequences

**Positive**
- `reconcile` is deterministic and unit/property-testable in isolation (quality goal #1).
- A between-session settings change cannot corrupt an in-flight restore.

**Negative**
- The snapshot is larger and carries a schema version; changing its shape later needs versioning/migration.

**Neutral**
- Snapshot validity (schema version, defined state, non-negative durations) is gated on restore (AC-14).

## Links

- Spec: [[../spec.md]] §1 ¶3, §6 (Reconciliation determinism), AC-10, AC-10b, AC-14
- SAD: [[../sad.md]] §4, §8
- Related ADR: [[0001-host-driven-pure-reducer]], [[0004-engine-owns-snapshot-type]]
