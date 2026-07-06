---
status: Living
updated_at: "2026-07-06"
---

# Domain Context — menu-bar-mvp

<!--
CONTEXT.md is the domain glossary — not a spec and not a scratch pad. NO implementation
detail here (no datastore/broker/framework names, no API contracts) — only domain words
and the boundaries between them.

This feature is the first UI surface over timer-core, reusing its core domain terms.
New UI-specific terms are captured here if they carry business meaning (as opposed to
framework concepts like "NSPopover" or "NSStatusItem" — those belong in the SAD).
-->

## Glossary

<!-- Inherited from timer-core (spec §1 reference). Augment only with new domain terms specific to this surface. -->

- **`AppSettings`** — the value the engine reads its six timer parameters from (focus duration, short/long-break durations, focuses-before-long-break threshold, overtime flag, auto-start flag). NOT owned or edited by the engine — editing/validating/persisting it is a separate feature (§3); the engine only consumes it.
- **`awaitingNext`** — the resting state after a segment ends while auto-start is off: the segment is complete and the cycle position is remembered, and the single `startNext` command begins the next segment the cycle dictates. NOT `idle` — `idle` is the fresh nothing-started engine with no remembered cycle position, whereas `awaitingNext` holds a pending next segment.
- **cycle position** — where the Engineer is in the `focus → break → focus …` pomodoro sequence, together with the long-break tally, so the next segment (and long vs short break) is correctly sequenced. NOT the same as the current state — it is remembered across `awaitingNext` and embedded in the snapshot for restore.
- **Engineer** — the launch-target end-user of FocusBar — a software / platform / DevOps engineer or tech lead running deep-work sessions — and the sole human actor who issues the start / pause / resume / finish / convert / cancel commands to the engine. NOT the host loop — the host loop is the software that drives `tick(now)` / `reconcile` at the 1 s cadence, whereas the Engineer is the human issuing intent commands.
- **`FocusSession`** — the recorded domain value a completed focus emits, carrying its planned, actual, and overtime durations as three separate values (plus the optional opaque title). NOT emitted by a break — completing a break is a pure state transition that records no session value.
- **long-break tally** — the running count of focuses that each reached zero, used to decide when the next break is a long break; reset to zero when a long break starts or the engine returns to `idle`. NOT incremented by a focus ended early before zero (AC-17) nor by a break.
- **overtime** — the first-class state a focus enters when it reaches zero with overtime enabled, counting **up** from the zero-crossing until finished or converted to a break; its duration is only the time accrued strictly after zero. NOT a break behaviour — breaks never enter overtime (AC-12).
- **segment** — one focus or one break instance; the unit at whose entry the five latched settings are read and held. NOT the whole cycle — a cycle is a sequence of segments.
- **snapshot** — the serializable value capturing the engine's current state plus the five latched settings, the long-break tally, and the cycle position, from which `reconcile(snapshot, now)` deterministically restores the correct state. NOT persistence — the engine emits the snapshot but writes nothing to disk; a later feature stores it (§3).

## Out of scope

- **`FocusMode` / presets** — choosing which durations apply happens upstream; the engine treats focus duration as a single injected `AppSettings` value (§3).
