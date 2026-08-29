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
- [x] A build-time check confirms no second `ModelContainer` construction is added to `App/FocusBar`
      for settings. **Closed** (review round 4, F7; downgraded round 5, NEW-8; resolved round 6,
      RD6-6; scope corrected round 7, R7-10; mechanism REDESIGNED round 12, R12-1/R12-2 after four
      rounds — R8-2, R9-2, R10-2, R11-1 — each found the growing spelling enumeration missed one
      more construction shape; extracted to `scripts/check-single-settings-container.sh` round 13,
      R13-1..R13-4, after four MORE bypasses found in one round): `AppComposition.makeStores(from:)`
      is proven single-container by `CompositionSettingsWiringTests.makeStoresSharesOnePhysicalContainer`
      against the real production entry point. `make vet`'s `check-single-settings-container` target no
      longer enumerates spellings — it counts every OCCURRENCE (not matching line) of the
      `ModelContainer` token outside the `struct ResolvedStore { … static func makeStoreContainer { … } }`
      zone (not merely `makeStoreContainer`'s own line range — the zone starts at `ResolvedStore`'s own
      opening brace), scanning every `.swift` file under both `App/FocusBar` and
      `Packages/FocusData/Sources` (not one hardcoded filename, and not just one of the two legitimate
      SwiftData locations CLAUDE.md names), as a plain build-time shell script OUTSIDE the App
      Sandbox entirely (round 5's attempt ran it as an in-process `xcodebuild test` case, which is
      what hit the TCC prompt). Mutation-verified against all eleven historical bypass shapes.
      Residual, honestly: still a text scan, not a parser — a type-erased return or reflection-built
      container, where the literal token never appears at all, is not caught, nor is a string literal
      containing the literal text `"ModelContainer"`; tracked in `sad.md` §11.
- [ ] `AppDelegate.isRunningUnitTests` continues to skip all of this wiring, exactly as the existing
      session-persistence composition-root code does.
- [ ] lint + vet clean.

## Notes

This is the point where `AC-12` becomes concretely checkable: one container, one `ModelContainer`
construction path, both `SessionStore` and `SettingsStore` built from it.
