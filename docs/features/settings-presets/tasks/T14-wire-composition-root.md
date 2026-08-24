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
- [x] A build-time check confirms no second `ModelContainer` call site is added to `FocusBarApp.swift`
      for settings. **Closed** (review round 4, F7; downgraded round 5, NEW-8; resolved round 6,
      RD6-6; scope corrected round 7, R7-10): `AppComposition.makeStores(from:)` is proven
      single-container by `CompositionSettingsWiringTests.makeStoresSharesOnePhysicalContainer`
      against the real production entry point. The remaining gap — the one production call site that
      reaches it, `applicationDidFinishLaunching`, guarded off under `xcodebuild test` by
      `isRunningUnitTests` — is now covered too: `make vet`'s `check-single-settings-container` target
      counts `ModelContainer(` call sites in `FocusBarApp.swift` as a plain build-time shell script,
      OUTSIDE the App Sandbox entirely (round 5's attempt ran it as an in-process `xcodebuild test`
      case, which is what hit the TCC prompt). Mutation-verified: inlining a second
      `ModelContainer(…)` at the production call site turns `make vet` red. Wired into `make test`'s
      prerequisites since round 7 (R7-3), so it now runs on every gate invocation, not only a
      developer's manual `make vet`. Scoped to `FocusBarApp.swift` only, not the whole repo — a
      second `ModelContainer` elsewhere in the tree, or a second store *location*, is not caught by
      this grep; this line's wording is corrected to say so rather than claim "repo-wide."
- [ ] `AppDelegate.isRunningUnitTests` continues to skip all of this wiring, exactly as the existing
      session-persistence composition-root code does.
- [ ] lint + vet clean.

## Notes

This is the point where `AC-12` becomes concretely checkable: one container, one `ModelContainer`
construction path, both `SessionStore` and `SettingsStore` built from it.
