---
id: T8
title: "Coordinator: wake realignment (flow 3)"
layer: "app"
deps: ["T7"]
acs: ["AC-02", "AC-09b"]
files_hint: ["App/FocusBar/Session/SessionPersistenceCoordinator.swift", "App/FocusBar/System/AppLifecycleObserver.swift", "App/FocusBarTests/SessionPersistenceCoordinatorTests.swift"]
owner: "Tech Lead"
estimate: "M"
status: "todo"
---

# T8 — Coordinator: wake realignment (flow 3)

## Why

Derives from [sad.md §6, flow 3](../sad.md): identical read → reconcile → apply sequence to T7's
restore, but deliberately **silent** — no banner, however many times the Mac wakes (spec AC-02, and
the glossary distinction between "restore" and "wake alignment" in
[CONTEXT.md](../CONTEXT.md)).

## What

`AppLifecycleObserver.swift` — a new type subscribing to `NSWorkspace` sleep/wake notifications,
calling a new `realignAfterWake()` entry point on the coordinator (distinct from `restore()` — the
only difference is which notice, if any, gets queued).

`realignAfterWake()` on the coordinator: load the snapshot, `reconcile` against the current clock,
apply the result, record any completed focus — but queue **no** restore banner. If the snapshot's
`capturedAt` is later than now (the clock moved backward), the engine's own clamp-to-zero handles it;
the coordinator does not special-case this itself (AC-09b is an engine guarantee, not a coordinator
one — this task only proves the coordinator doesn't interfere with it).

## Definition of Done

- [ ] Unit test: `AppLifecycleObserver` calls `realignAfterWake()` on a simulated wake notification.
- [ ] Integration test: a wake realignment with an injected `Clock` produces the aligned state with
      **zero** notice flags set — contrast-tested against T7's restore, which does set the banner
      flag for the same underlying reconcile call.
- [ ] Integration test: a snapshot with `capturedAt` later than the injected clock's `now` (backward
      clock) preserves the session rather than resetting it (AC-09b) — asserts on the coordinator's
      output, not by re-testing the engine's own clamp logic (already covered upstream).
- [ ] lint + vet clean.

## Notes

`AppLifecycleObserver` is scaffolded here with only its sleep/wake wiring; T9 adds the
launch/terminate hooks to the same file.
