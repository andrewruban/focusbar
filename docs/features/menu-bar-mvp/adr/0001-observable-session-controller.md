---
status: Accepted
owner: "Tech Lead"
reviewers: ["Tech Lead"]
updated_at: "2026-07-06"
feature_size: "S"
ticket: "menu-bar-mvp (Month 1 / v0.1.0)"
---

# 0001 — Hold the engine in an @Observable @MainActor session controller

- **Status:** Accepted
- **Date:** 2026-07-06
- **Deciders:** Tech Lead (with the user during the design Socratic walk)

## Context

`timer-core` exposes `TimerEngine` as a value `struct` with `mutating` commands and a `public`
read-only `var state` (module-internal write inside `FocusCore`; read-only from the app); the
contract (§4) requires the host to confine all
`start`/`tick`/command/`reconcile`/`snapshot` calls to **one actor** (no internal locking). The menu-bar
surface needs a single owner that mutates the engine, re-reads `state`, and republishes it to both the
AppKit status item and the SwiftUI popover. This is the central observation seam of the whole feature.

## Decision drivers

- Contract §4: non-concurrent reducer — the host must serialize all engine calls on one actor.
- `architecture-map.md` §Conventions: "`@Observable` view models reading the core via Observation; no event bus in v1."
- Top-3 quality goal #1 (truthful ≤ 1 s display): view updates must fire whenever `state` changes.
- macOS 14.0+ minimum — the Observation framework (`@Observable`) is available.

## Considered options

1. **`@Observable @MainActor final class SessionController`** — a reference-type owner holding `private var engine: TimerEngine`; SwiftUI observes it directly, AppKit reads it on the main actor.
2. **`ObservableObject` + `@Published` (Combine)** — the older reference-type pattern; republish via `objectWillChange`.
3. **Controller-less value-state** — thread the `TimerEngine` struct through SwiftUI `@State` with no reference-type owner.

## Decision outcome

**Chosen:** Option 1 — an `@Observable @MainActor final class SessionController`. `@MainActor` gives the
single-actor confinement the contract demands for free; `@Observable` (macOS 14 Observation) gives
fine-grained view invalidation without `@Published` boilerplate, matching the repo convention. The
controller is the natural home for the tick loop (ADR-0002) and the `NSStatusItem` (ADR-0003), which live
outside the SwiftUI view tree.

## Consequences

**Positive**
- Single-actor confinement is enforced by the type system (`@MainActor`), not by discipline.
- SwiftUI popover + AppKit title observe one source of truth; no divergence.
- Matches the architecture-map convention, so downstream features extend a familiar shape.

**Negative**
- All engine access is pinned to the main actor — acceptable for a 1 Hz UI-only app, but it means no off-main engine work (none is needed in the MVP).

**Neutral**
- Switching to Combine later is possible but would touch every observer; there is no reason to.

## Links

- Spec: [[../spec.md]]
- SAD: [[../sad.md]] §4, §5
- Related ADR: [[0002-async-task-tick-loop]] · [[0003-nsstatusitem-popover-menu-bar]]
