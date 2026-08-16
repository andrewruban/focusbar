---
status: Accepted
owner: "Andrii R"
reviewers: []
updated_at: "2026-08-16"
feature_size: "M"
ticket: "settings-presets"
---

# 0002 — Extend the existing SessionPersistenceCoordinator for settings

- **Status:** Accepted
- **Date:** 2026-08-16
- **Deciders:** Andrii R (during the `design` Socratic walk)

## Context

This feature adds a new durable write path (rhythm settings) to a store that already has exactly one
coordinator — `SessionPersistenceCoordinator` — as its sole write seam, per the project's architecture
boundary. Spec §8 OQ-1 left open whether a settings write should share the session write's
consecutive-failure counter, deferred explicitly to this design stage.

## Decision drivers

- The project's architecture boundary: "all store access goes through `SessionPersistenceCoordinator`,
  which is the only path to the store... a write that bypasses it is a failure nothing counts."
- Spec AC-10: a settings failure must never be read as session loss, nor mask one — the two failure
  classes must stay legible independently.
- Spec §8 OQ-1's own stated default: settings failures counted and surfaced separately from
  session-durability failures.

## Considered options

1. **Extend the existing coordinator** — `SessionPersistenceCoordinator` gains a settings write path
   and a second, independent consecutive-failure counter.
2. **A new, separate `SettingsPersistenceCoordinator`** — its own type, wired independently at the
   composition root, sharing the same `ModelContainer`.

## Decision outcome

**Chosen:** Option 1 — extend the existing coordinator. Keeps the "only path to the store" rule
literally true with no architecture override needed; the two independent counters satisfy OQ-1's
separation requirement without introducing a second seam whose failure accounting nothing currently
audits.

## Consequences

**Positive**
- A single seam for every store write, matching the existing architecture boundary exactly.
- Spec §8 OQ-1 closed with no architecture-boundary amendment required.

**Negative**
- The coordinator's responsibility grows — it now owns two independent failure-tracking mechanisms
  instead of one, which its dense doc-comment convention (recording which failure forced each shape)
  must extend to cover for the new counter.

**Neutral**
- A future feature needing a third durable concern (e.g. Month 4's capped task-history list) will face
  this same fork again — this ADR's reasoning applies to it too.

## Links

- Spec: [[../spec.md]] (§8 OQ-1, AC-10)
- SAD: [[../sad.md]] §4
- Related ADR: [[0001-host-swiftui-content-in-nswindow]]
