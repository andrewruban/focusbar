---
status: Accepted
owner: "Andrii R"
reviewers: []
updated_at: "2026-12-17"
feature_size: "M"
ticket: "today-worklog"
---

# 0005 — Keep aggregation and formatting as pure app-layer types

- **Status:** Accepted
- **Date:** 2026-12-17
- **Deciders:** the SAD's author, under the owner's standing instruction of 2026-12-17 to take the
  recommended option. Not individually reviewed by the owner (Andrii R).

## Context

Something must turn the day's entries into figures and Markdown. `ROADMAP.md` Month 5 calls it a
`StatsService`, and `docs/architecture-map.md` — written before any code existed — places
`StatsService` and `ExportManager` in `FocusCore/Services`. Since then `FocusCore` has become the
headless engine with a frozen public contract (`docs/features/timer-core/contracts/public-api.md`),
and the data this computation needs, a recording time and a note, exists only outside the engine's
types.

## Decision drivers

- SAD §2: `FocusCore`'s public API is frozen.
- Quality goals 1 and 2: aggregation, day attribution and the worklog bytes must be provable in
  fast unit tests with an injected clock and calendar (spec §6).
- No third-party dependencies and no new moving parts for a feature of size M.

## Considered options

1. **Pure value types and functions in the app target**, under `App/FocusBar/Today/`
   (`DayWindow`, `WorklogAggregator`, `WorklogFormatter`), tested in `App/FocusBarTests`.
2. **Services in `FocusCore`**, as the architecture map drew them — adds public API to the frozen
   contract and a dated, noted record type the engine has no use for.
3. **A new local package** for the worklog core — headless `swift test`, at the cost of a third
   package, new `project.yml` and `Makefile` wiring, and a dependency edge to `FocusData` for
   `WorklogEntry`.

## Decision outcome

**Chosen:** Option 1. The computation is small, has exactly one consumer, and is fully testable as
pure functions wherever it lives; the app target is the only place that adds neither public API to
the frozen engine nor a new package to build and wire. The gate already runs the app's tests.

"Pure" is a rule, not a description: these types import Foundation only, take the calendar, time
zone and "now" as arguments, and hold no reference to a store, a model or a view.

## Consequences

**Positive**
- `FocusCore`'s contract document is untouched.
- The rounding rule, the pomodoro rule and the escaping rule each live in one function with one
  test file.

**Negative**
- These tests run only under `xcodebuild`, not `swift test`, so the fast package loop does not
  cover them.
- The architecture map and the roadmap's `StatsService` wording no longer describe the code. The
  map was already stale; this widens the gap until `survey` is re-run.

**Neutral**
- If a second consumer appears (a history view, a widget), moving pure types into a package is a
  mechanical change.

## Links

- Spec: [[../spec.md]] AC-01, AC-02, AC-06, AC-07, AC-15; §6 (aggregation, day attribution)
- SAD: [[../sad.md]] §5
- Related ADR: [[0006-fix-the-worklog-as-a-locale-independent-escaped-markdown-grammar]]
