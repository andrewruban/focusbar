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
- [x] A build-time check confirms no second `ModelContainer` construction is added for settings.
      **Closed** (review round 4, F7; downgraded round 5, NEW-8; resolved round 6, RD6-6; scope
      corrected round 7, R7-10; text-scan mechanism redesigned repeatedly rounds 8–13 — R8-2, R9-2,
      R10-2, R11-1, R12-1/R12-2, R13-1..R13-4 — each round finding a new bypass; **retired and
      replaced round 14, R14-AC12** after five MORE bypasses were found in one round, including
      leading-dot type inference that defeats a token scan by construction): the enforcement is no
      longer a source-text scan at all. `AppComposition.resolveLaunchStores(controller:url:)` is now
      the ONE function `applicationDidFinishLaunching` calls for all store construction (folding in
      what `makeStoreContainer` + `makeStores` + `makePersistence` used to do separately, inlined at
      that call site), and
      `CompositionSettingsWiringTests.launchProductionStoreWiringSharesOnePhysicalContainer` calls
      that SAME function — not a duplicate — against a real on-disk container at a scratch URL,
      writes through both stores, reopens the URL from independent instances, and asserts both
      writes round-trip through the one physical file. This is a BEHAVIORAL proof of the actual
      invariant, immune to the syntactic bypass classes (type inference, aliasing, scope gaps,
      comment/string interaction, shell-interpreter mismatches) that defeated the text scan.
      Mutation-verified against the leading-dot-inference and `typealias` bypasses specifically.
      Residual, honestly: an UNRELATED second `ModelContainer` construction added directly inside
      `applicationDidFinishLaunching`, alongside its call to `resolveLaunchStores`, remains uncaught
      — the same residual every other extraction from that delegate method carries; tracked in
      `sad.md` §11.
- [ ] `AppDelegate.isRunningUnitTests` continues to skip all of this wiring, exactly as the existing
      session-persistence composition-root code does.
- [ ] lint + vet clean.

## Notes

This is the point where `AC-12` becomes concretely checkable: one container, one `ModelContainer`
construction path, both `SessionStore` and `SettingsStore` built from it.
