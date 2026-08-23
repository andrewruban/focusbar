---
id: T14
title: "Wire settings into the composition root"
layer: "wiring"
deps: ["T3", "T5", "T7", "T8", "T12"]
acs: ["AC-02", "AC-12"]
files_hint: ["App/FocusBar/FocusBarApp.swift"]
owner: "Tech Lead"
estimate: "M"
status: "todo"
---

# T14 — Wire settings into the composition root

## Why

Derives from [sad.md §5](../sad.md) (C4 Container view: `App/FocusBar` is the composition root) and
[spec AC-12](../spec.md): settings live in the same App Sandbox store session-persistence already
uses — no second location, no separate boundary.

## What

`App/FocusBar/FocusBarApp.swift`:

- Constructs the real `SettingsStore(container:)` from the same `ModelContainer` session-persistence
  already resolves (T1's `SchemaV2`, promoted) — not a second container.
- Loads the stored rhythm (via the coordinator's T7 path) before the menu bar renders.
- Adds the ⌘, settings command to the app's menu, invoking `SettingsWindowController` (T12).
- Passes the resolved store's durability through to the existing `markStoreNotDurable`/T8 path
  unchanged.

## Definition of Done

- [ ] The app launches, opens settings, edits and commits a rhythm change, quits, and relaunches with
      the same rhythm offered back — against the real (non-mock) store. **Still unchecked** — manual,
      against the real app bundle, not yet run (review round 4, F19).
- [ ] A repo-wide check confirms no second `ModelContainer`/store location is created for settings.
      **Partially closed** (review round 4, F7; downgraded round 5, NEW-8): `AppComposition.makeStores(from:)`
      is proven single-container by `CompositionSettingsWiringTests.makeStoresSharesOnePhysicalContainer`
      against the real production entry point — but that proves the FUNCTION, not the one call site
      that actually reaches it. `applicationDidFinishLaunching`'s call to `makeStores` is guarded off
      under `xcodebuild test` by `isRunningUnitTests`, so nothing catches a future edit that inlines a
      second `ModelContainer(…)` at that call site instead of going through `makeStores`. A source-text
      structural check was attempted and reverted the same round (the sandboxed test host hangs on a
      TCC prompt reading a file outside its container). Tracked as debt, `sad.md` §11.
- [ ] `AppDelegate.isRunningUnitTests` continues to skip all of this wiring, exactly as the existing
      session-persistence composition-root code does.
- [ ] lint + vet clean.

## Notes

This is the point where `AC-12` becomes concretely checkable: one container, one `ModelContainer`
construction path, both `SessionStore` and `SettingsStore` built from it.
