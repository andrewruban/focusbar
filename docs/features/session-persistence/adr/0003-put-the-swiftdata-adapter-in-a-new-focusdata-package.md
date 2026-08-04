---
status: Accepted
owner: "Architect / Tech Lead"
reviewers: ["Tech Lead"]
updated_at: "2026-08-04"
feature_size: "M"
ticket: "ROADMAP Month 2 — v0.2.0 persistence & restore (trust gate, N1)"
---

# 0003 — Put the SwiftData adapter in a new FocusData package

- **Status:** Accepted
- **Date:** 2026-08-04
- **Deciders:** Architect / Tech Lead, with the developer during the design walk

## Context

The repository today has exactly two code units: `Packages/FocusCore` (the frozen, pure engine) and
`App/FocusBar` (the thin SwiftUI/AppKit target). The one existing port, `Clock`, is declared in
`FocusCore/Ports/Clock.swift` and implemented by `SystemClock` in the app, wired at
`App/FocusBar/FocusBarApp.swift:43`.

`session-persistence` introduces the first adapter with real weight — SwiftData `@Model` types, a
`SchemaV1` versioned schema, a model container, and migration plumbing. The `SessionStoring` port
belongs in `FocusCore/Ports/` either way (that is the settled convention).

**This is a confirmation, not an open choice.** The project-wide `docs/adr/0003-persistence-swiftdata.md`
(Status: **Accepted**) already states that "`@Model` types live in `Packages/FocusData`; all access is
behind the `SessionStoring` / `SettingsStoring` ports". That package simply does not exist yet — no
feature has needed it until now. This ADR therefore records the *materialization* of a standing
decision and the reasoning that survives re-examination, so a reader six months from now does not
mistake `FocusData` for an unconsidered inheritance.

## Decision drivers

- **§2 Conventions** — the core must never import SwiftData; today that rule is upheld by discipline alone.
- **QG-3 Invisibility** and spec §6's timing budgets — the store's behaviour needs fast, repeatable measurement.
- The existing test split: `swift test` runs the 82 core tests in ~0.015 s, while app-target tests require an `xcodebuild` run against a macOS destination.
- ROADMAP Months 3 and 5 add `SettingsStore` and `StatsService` — this layer grows.
- `docs/adr/0002-module-structure-spm-core-thin-app.md` — local SPM packages plus a thin app target is the standing structural decision.

## Considered options

1. **A new `Packages/FocusData` SPM package** — `@Model` types, `SchemaV1`, and the `SessionStoring` implementation live there; `project.yml` gains the package and the app target gains the dependency. **This is what `docs/adr/0003` already mandates.**
2. **Inside the app target (`App/FocusBar/Data/`)** — the adapter sits beside `System/SystemClock.swift`, where the only existing port implementation already lives. Selecting this would require **superseding the standing `docs/adr/0003`**, so it was weighed as a deliberate reversal, not as a free choice.

## Decision outcome

**Chosen: Option 1 — a new `FocusData` package**, confirming the standing project decision rather
than revisiting it. The reasoning still holds on re-examination: it converts a convention into a
compiler guarantee, since with SwiftData confined to a package the core does not depend on, "the core
never imports SwiftData" stops being a rule someone can break by accident. It also puts the storage
tests in the fast `swift test` lane, which matters because this month's test burden is the restore
matrix and crash-injection suites — the ones most likely to be run repeatedly. Option 2 is cheaper
this month, but it costs a superseded ADR now and an extraction in Months 3 and 5 with more callers
attached.

## Consequences

**Positive**
- The core-purity boundary is enforced by the build graph, not by review.
- Storage and restore-matrix tests run in the fast SwiftPM lane with an in-memory container.
- Months 3 (`SettingsStore`) and 5 (`StatsService`) have a home that already exists.
- Matches the standing `docs/adr/0002` structure and finally materializes what `docs/adr/0003` already mandated.

**Negative**
- One-off build overhead: a new `Package.swift`, a new test target, a `project.yml` package entry and dependency, and a CI job that covers the new package.
- SwiftData is happiest close to an app bundle; package tests must explicitly use an **in-memory** `ModelContainer`, or they will write real files during a test run.

**Neutral**
- The port stays in `FocusCore/Ports/`, so `FocusData` depends on `FocusCore` and the app depends on both — a straight line, no cycles.
- `docs/architecture-map.md` is stale and must be refreshed by `survey` after this feature lands; this ADR is what finally makes its `FocusData` entry true.

## Links

- Spec: [[../spec.md]] — §6 (timing budgets), §6.1
- SAD: [[../sad.md]] §4, §5
- Related: [[0002-hold-the-live-snapshot-and-the-history-in-one-transactional-store]], `docs/adr/0002-module-structure-spm-core-thin-app.md`
