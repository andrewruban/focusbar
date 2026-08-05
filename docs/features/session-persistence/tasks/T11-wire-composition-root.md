---
id: T11
title: "Wire the store and coordinator into the composition root"
layer: "wiring"
deps: ["T10", "T5"]
acs: []
files_hint: ["App/FocusBar/FocusBarApp.swift"]
owner: "Tech Lead"
estimate: "S"
status: "todo"
---

# T11 — Wire the store and coordinator into the composition root

## Why

Derives from [sad.md §5](../sad.md): `FocusBarApp.swift` is where every prior port has been wired
(`Clock` → `SystemClock`, `AppComposition.makeMenuBar(clock:)`) — this task follows that exact
precedent for `SessionStoring` → `SessionStore` and the new coordinator + lifecycle observer.

## What

In `applicationDidFinishLaunching`: construct the real `StoreContainer`/`SessionStore` (T5), build
`SessionPersistenceCoordinator` (T6–T10) with it, wire `AppLifecycleObserver` (T8/T9) to the app
delegate's lifecycle methods, and call `coordinator.restore()` **before** `AppComposition.makeMenuBar`
renders the menu bar — so the Engineer never sees a flash of idle before the real restored state
appears.

## Definition of Done

- [ ] The app launches, shows the correct restored (or idle) state immediately, ticks correctly, and
      terminates cleanly using the **real** `SessionStore` — no mock, no in-memory-only path.
- [ ] `applicationWillTerminate` is wired to `flushBeforeExit()` (T9) and actually awaits it.
- [ ] Existing `menu-bar-mvp` tests (`CompositionTests.swift`, `ScaffoldSmokeTests.swift`) still pass
      unmodified — this task adds construction, it doesn't change the existing composition contract.
- [ ] lint + vet clean.

## Notes

This is the first point in the epic where the full stack runs together — a good moment to do a manual
smoke run (launch, start a focus, quit mid-session, relaunch, confirm restore) before T12/T13 build on
top of it.
