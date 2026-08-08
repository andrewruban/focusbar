---
status: Draft
owner: "Lib owner (FocusCore)"
updated_at: "2026-08-08"
contract: public-api.md
surface: library-sdk
last_reconcile: "2026-08-08 — session-persistence added previewReconcile; F6 closed"
---

# API sync report — timer-core

Drift check for [`public-api.md`](./public-api.md). The contract form is **`library-sdk`** (public Swift
signatures), so the standard HTTP checklist is read in its library analogue:
`endpoint↔model → signature↔model`, `error-code↔repo → error↔ADR`, `validation↔constraint` (unchanged),
`OpenAPI↔sequence → signature↔sequence`.

## Inputs read

| Input | Status | Used for |
|---|---|---|
| `data-model.md` | ✓ found | value types, fields, invariants |
| `sad.md` §6 (8 flows) | ✓ found | command list, error/guard branches, restore cases |
| `sad.md` §4/§5, ADR-0001..0005 | ✓ found | reducer shape, overtime state, reconcile purity, snapshot ownership, error model |
| `spec.md` §4/§5 | ✓ found | 7 user stories, 20 ACs |
| `sad.md` frontmatter `target_surfaces` | ✓ `[library-sdk]` | contract form (read, not re-derived) |
| async flows | none | → **no `events.md`** (§6 note: synchronous in-process engine) |

## Forward drift checklist (contract derived correctly)

| # | Check (library-sdk analogue) | Result |
|---|---|---|
| 1 | **signature ↔ model** — every public field traces to a `data-model.md` column | ⚠ **1 gap** — `CyclePosition` shape (F2, under-specified). `Snapshot.capturedAt` **now in the model** (F1 closed via `--reconcile`). All other fields ✓ |
| 2 | **error ↔ ADR** — every typed error exists in the decided error model | ✓ `TimerError.nonPositiveFocusDuration` ↔ ADR-0005 + AC-07; illegal transitions = no-op (no error) ✓ |
| 3 | **validation ↔ constraint** — every guard traces to a model/AC constraint | ✓ `focusDuration > 0` guard ↔ data-model constraint + AC-07 (applied at **every** focus entry — `start` + `startNext`) |
| 4 | **signature ↔ sequence** — every command appears in a §6 flow | ⚠ **2 gaps** — `updateSettings` (F5, no flow) & `snapshot()` producer (F5b, only the *load* is shown). All 10 other commands ✓ |

## Back-feed coverage cross-check (bidirectional)

- **Every §5 AC → ≥ 1 API element:** ✓ all 20 ACs mapped (see `public-api.md` §6). No AC unmapped.
- **Every command → a §4 US + ≥ 1 AC:** ✓ (see `public-api.md` §6 footer). No orphan command.
- **Every §6 `alt` branch → a contract response:** ✓ — Flow 2/8 restore branches → `reconcile` rows (§3);
  Flow 7 guard branches → `throws` / no-op; Flow 4/5 emit branches → `FocusSession?` returns.
- **API elements the contract needs but no §6 flow shows:** `updateSettings` (F5) and the `snapshot()`
  producer (F5b) — recorded below as OQs owned by the upstream stage, not silently absorbed.

## Field-origins table (one row per public element)

`origin`: the input a field/signature traces to. `confidence`: **high** = copied verbatim; **med** =
derived from an AC/ADR with a shape choice; **low** = under-specified upstream, modelled minimally here.

| Public element | Origin | Confidence |
|---|---|---|
| `FocusSession.{id,planned,actual,overtime,title}` | data-model §FocusSession | high |
| `Snapshot.{schemaVersion,state,latched,cycle}` | data-model §Snapshot | high |
| `Snapshot.capturedAt` | data-model §Snapshot (added via `--reconcile`) + AC-11 + AC-14 | high *(was low → F1, now closed)* |
| `LatchedSettings.*` (5 fields) | data-model §LatchedSettings | high |
| `AppSettings.*` (6 fields) | data-model §AppSettings | high |
| `Cycle.{currentSegment,longBreakTally,position}` | data-model §Cycle | high |
| `CyclePosition` (members) | data-model §Cycle (type named, members not) | **low → F2** |
| `SegmentKind` | data-model (`focus\|break(short\|long)`) | high |
| `TimerState` cases | data-model §64 + spec §1¶3 state set | high |
| `TimerState` **payloads** (`remaining`/`elapsed`) | D2 (ADR-0002); spec §6 cadence | med |
| `Paused` (frozen remaining + segment) | AC-06/20/10b — internal representation | med → F4 |
| `TimerError.nonPositiveFocusDuration` | ADR-0005 + AC-07 | high |
| `TimerEngine.init(clock:)` | D3; architecture-map §68/§84 | high |
| `start` / `tick` / `pause` / `resume` / `endFocus` / `finishOvertime` / `convertToBreak` / `startNext` / `cancel` / `reconcile` | §6 Flows 1–8 | high |
| command return `FocusSession?` | D1 | med |
| `snapshot()` producer | §3 persistence handoff (load shown, produce implied) | med → F5b |
| `updateSettings(_:)` | AC-15/AC-10b "auto-start read live" + parameter-free `tick` | med → F5 |

## Findings & resolutions (4-state)

Load-bearing API-shape forks (return shape D1, timing readout D2, time source D3) were resolved
interactively with the owner before writing — recorded in `public-api.md` §0. Remaining findings:

| # | Sev | Finding | 4-state resolution |
|---|---|---|---|
| **F1** | ~~core~~ **closed** | `Snapshot.capturedAt: Instant` was required by AC-11 (elapsed across relaunch) & AC-14 (future-timestamp gate) but was absent from `data-model.md` §Snapshot. | **Fixed (upstream) → `data-model.md` §Snapshot gained `capturedAt`** during `--reconcile` (2026-07-05, owner-authorized; the model's own prose already presumed the field). Field-origin tightened low→high. `reconcile` is now a sound pure function of `(snapshot, now)`. |
| **F2** | low | `CyclePosition` is named in `data-model.md` §Cycle but has no members; contract models it as a two-phase marker (`focusPhase`/`breakPhase`). | **Accept** (contract) + note for `data-model` to firm up during `implement`. Low blast radius — internal to `Cycle`. |
| **F3** | — | **Resolved.** Artifact conflict on the time source: spec §1¶3 / sequence labels write `tick(now)` (parameter) vs architecture-map §68/§84 / SAD §2/§5 (injected `Clock`). | **Fixed (contract) → injected `Clock` (D3)**, owner-confirmed. The spec's `(now)` reads as the logical input obtained from `clock.now`. |
| **F4** | note | `Paused` struct introduced to hold frozen `remaining` + `segment` so `resume` restores focus-vs-break (AC-06/20) and a paused snapshot restores time-invariantly (AC-10b). No named data-model entity. | **Accept** — internal representation of the `.paused` case; fully AC-traced. |
| **F5** | med | `updateSettings(_:)` is needed to deliver a **live** `autoStartEnabled` (read at each terminal boundary, AC-15/AC-10b) and the next segment's latched-5, but **no §6 flow shows mid-session settings delivery** into a parameter-free `tick`. | **Save-as-OQ → owner `sequences`**, due before finalize. Recommended: add a short "settings delivered live" flow (host → engine), *or* confirm the engine holds settings from `start` + `updateSettings`. Contract includes the method now (marked ⚠). |
| **F5b** | low | `snapshot()` producer: Flow 2 shows the host *loading* the last snapshot but no flow shows the engine *producing* it, though §3 (persistence stores "the live snapshot") + ADR-0004 (engine owns it) require a producer. | **Accept** — clear consequence of ADR-0004; a `snapshot()` accessor is the minimal producer. Optional: `sequences` add the persist arrow. |
| **F6** | note | `previewReconcile(_:) -> FocusSession?` added by `session-persistence` (not this feature) after this contract was written — a non-mutating wrapper around `reconcile(_:)` over a scratch value-copy, so `restore()` can discover a completed focus in a snapshot it must not apply live. Flagged by `session-persistence`'s own review (round 12, F140): the addition breached this doc's "frozen, consumed only through `snapshot()`/`reconcile()`" framing without updating it. | **Fixed (contract) →** added to `public-api.md` §2 with its own doc comment. Adds no new engine behaviour (it only re-invokes the existing `reconcile`), so no AC re-trace needed — recorded here for the cross-feature paper trail. |

**Reconcile note (2026-07-05):** F1 (the core signature↔model gap) was closed by the owner-authorized
one-row addition of `Snapshot.capturedAt` to `data-model.md` — the model's own prose (future-timestamp
rule, AC-11 fixture) already presumed the field, so this fixed an internal model inconsistency too. F5
remains the analogous back-feed to `sequences`, carried below.

## Open questions raised (back-feed to upstream owners)

- [x] ~~**`Snapshot.capturedAt` missing from the data model.**~~ **Closed 2026-07-05** — added to
  `data-model.md` §Snapshot via `--reconcile`.
- [ ] **Live settings delivery flow.** How does the live `autoStartEnabled` (+ next-segment latched-5)
  reach a parameter-free `tick` at a terminal boundary? Contract assumes an `updateSettings(_:)` method;
  confirm or add a §6 flow. — owner: **`sequences`**, due: *before the contract is finalized*.

## Verdict

Contract **written and internally coherent**; all 20 ACs traced both directions. **1 upstream OQ remains**
(F5 med → `sequences`) to close before this contract is marked final — resolve it, then optionally
`/sdd:api timer-core --reconcile` again. F1 (core) is **closed**. No `events.md` (no async). Lint N/A
(no OpenAPI); the Swift signatures are checked by the compiler when `implement` builds the module.
