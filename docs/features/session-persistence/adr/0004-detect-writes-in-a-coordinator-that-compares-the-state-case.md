---
status: Accepted
owner: "Architect / Tech Lead"
reviewers: ["Tech Lead"]
updated_at: "2026-08-04"
feature_size: "M"
ticket: "ROADMAP Month 2 — v0.2.0 persistence & restore (trust gate, N1)"
---

# 0004 — Detect writes in a coordinator that compares the state case

- **Status:** Accepted
- **Date:** 2026-08-04
- **Deciders:** Architect / Tech Lead, with the developer during the design walk

## Context

Spec §6 sets two numbers that pull against each other: **≤ 1 write per state transition** and
**0 writes per tick**. Meeting them depends entirely on where the write is triggered.

The code makes this trap concrete. In `SessionController`, every command *and* every tick funnels
through one private method, `refresh()` (`App/FocusBar/Session/SessionController.swift:88`), which
re-reads `engine.state` and re-gates the tick loop. Writing inside `refresh()` would therefore write
once per second — roughly 86 400 writes a day — and break both NFRs at once.

Comparing the state values also does not work: `TimerState.focus(remaining:)` carries a payload that
changes on every tick, so `oldState != newState` is true every second even when nothing
architecturally happened. A transition must be judged on the **case** (`focus` / `overtime` /
`paused` / `breakRunning` / `awaitingNext` / `idle`), not the associated value. Separately, a
completed focus is surfaced as a **return value** — `tick()`, `endFocus()`, `finishOvertime()` and
`convertToBreak()` all return `FocusSession?` (lines 79–82) — so the trigger must observe both the
case change and that emitted record.

## Decision drivers

- Spec **§6** — 0 writes per tick; ≤ 1 write per state transition.
- **QG-3 Invisibility** (§1) — durability must cost nothing perceptible while merely counting.
- **QG-2 Record integrity** — the emitted `FocusSession` must never be dropped on the way to the store.
- `menu-bar-mvp` **ADR-0001** describes `SessionController` as the *observation seam*, not a side-effect coordinator.
- The existing 45 app tests construct `SessionController` directly; churn there is a real cost.

## Considered options

1. **A dedicated `SessionPersistenceCoordinator`** — owns the `SessionStoring` port, remembers the last persisted state case, and decides whether a write is owed; `SessionController` gains only a thin hook reporting "state changed, and here is any emitted record".
2. **Inside `SessionController`** — the controller takes the store in its initialiser (as it already takes `Clock`) and does the case comparison in `refresh()` itself.

## Decision outcome

**Chosen: Option 1 — a dedicated coordinator.** The write rule ("is this a transition, or just another
tick?") is the single most easily-broken invariant in the feature, and it deserves a type that can be
tested directly rather than a branch buried in a private method that also gates the tick loop. Keeping
it out of `SessionController` also preserves that type's stated role from `menu-bar-mvp` ADR-0001 — a
pure observation seam — and leaves all 45 existing app tests constructing it unchanged, with no store
double to thread through.

## Consequences

**Positive**
- The "transition vs tick" rule is a unit-testable object, directly targeted by the spec §6 write-count assertion.
- `SessionController` keeps its single responsibility; no existing test needs a mock store.
- The coordinator is the natural home for the AC-10 consecutive-failure counter, which would otherwise pollute the controller.

**Negative**
- One more type in the composition root and one more link in the chain from command to disk.
- The hook must carry **two** pieces of information (the new state and any emitted `FocusSession`), so it cannot be a bare `didSet` observer — a slightly wider seam than "state changed".

**Neutral**
- The coordinator, not the store, decides *when* to write; the store decides *how*. If write scheduling later needs debouncing or coalescing, this is where it goes.
- **Every** write path goes through the coordinator — the transition write, the record `reconcile` emits at launch, the wake realignment, and the final flush at termination. An earlier draft of this ADR routed restore around it as a "composition-root concern"; that was wrong, because §8 makes the coordinator the component that counts consecutive write failures for AC-10, and a bypassing write would be a failure nothing counts on exactly the launch and wake paths AC-02/AC-04 exercise. `AppLifecycleObserver` translates the four macOS lifecycle moments into coordinator calls.

## Links

- Spec: [[../spec.md]] — §6 (write frequency), AC-10
- SAD: [[../sad.md]] §5
- Related: [[0002-hold-the-live-snapshot-and-the-history-in-one-transactional-store]], `menu-bar-mvp` ADR-0001
