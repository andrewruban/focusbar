---
status: Accepted
owner: "Architect"
reviewers: ["Tech Lead"]
updated_at: "2026-07-05"
feature_size: "M"
ticket: "timer-core"
---

# 0004 — The engine owns the serializable snapshot value type

- **Status:** Accepted
- **Date:** 2026-07-05
- **Deciders:** Architect + author (Socratic walk)

## Context

The serializable snapshot is emitted by the engine and consumed by a later session-persistence
feature that stores and reloads it. Spec §8 OQ3 left ownership of the value type open (default:
the engine owns it). Design needs a concrete type for §5 and as the output of `reconcile`, so the
question is resolved now. This ADR closes spec §8 OQ3.

## Decision drivers

- Clean layering (`architecture-map.md`): `FocusCore` defines domain values + ports; adapters live outside; **core imports no persistence layer**.
- Reconciliation determinism (ADR-0003): the snapshot is `reconcile`'s input/output — it belongs where reconcile lives.
- Downstream (`data-model`, `api`) needs a fixed type to generate against.

## Considered options

1. **The engine owns `Snapshot`** — defined as a value type in `FocusCore`; persistence serializes/stores it.
2. **The persistence feature defines `Snapshot`** — the engine depends on the persistence module's type.

## Decision outcome

**Chosen:** Option 1 (engine owns it). Placing `Snapshot` (and its schema version) in `FocusCore`
keeps the core dependency-free — it never imports the persistence layer — and matches the existing
convention that domain values + ports live in `FocusCore`. Option 2 would invert the layering,
making the trust-critical core depend on a storage feature.

## Consequences

**Positive**
- Core stays dependency-free and pure; `reconcile`'s I/O type is co-located with it.
- `data-model` / `api` have a concrete, fixed type to target.

**Negative**
- The engine owns the snapshot schema version and its evolution/versioning going forward.

**Neutral**
- The persistence feature adapts (serializes) the engine's type rather than defining its own.

## Links

- Spec: [[../spec.md]] §8 (OQ3 — resolved here)
- SAD: [[../sad.md]] §4, §5
- Related ADR: [[0003-embed-latched-settings-in-snapshot]]
