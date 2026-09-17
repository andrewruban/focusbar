---
id: T3
title: "FocusData tests: history cap/dedup, note resolution, mute persistence"
layer: "tests"
deps: ["T2"]
acs: ["AC-04", "AC-05", "AC-11", "AC-12", "AC-13"]
files_hint: ["Packages/FocusData/Tests/FocusDataTests/"]
owner: "Andrii R"
estimate: "M"
status: "todo"
---

# T3 — FocusData tests: history cap/dedup, note resolution, mute persistence

## Why

Derives from [spec AC-04/AC-05/AC-11/AC-12/AC-13](../spec.md) and
[data-model.md](../data-model.md)'s domain invariants — the store-level proof that
`SessionEnrichmentStore` (T2) actually holds these guarantees.

## What

Swift Testing suite covering: 20-entry eviction + case-insensitive dedup-and-bump (AC-04); removing
one history entry leaves the other 19 + all recorded session titles untouched (AC-05); a note
attached then "re-reconciled" (simulate by re-invoking the write path `SessionStore` would use for
the same session id) survives unchanged (AC-13); a resolved-with-no-text row reads as "skipped", no
row reads as "pending" (AC-12); mute preference round-trips (AC-11).

## Definition of Done

- [ ] All five invariants above have a passing test each
- [ ] Tests run via `swift test --package-path Packages/FocusData --no-parallel` (matching the
      repo's SwiftData-concurrency-safe convention)
- [ ] lint + vet clean

## Notes

Reuses `Packages/FocusData/Tests/FocusDataTests/Support/Builders.swift`'s pattern — add
`makeStoredSessionNote`/`makeStoredRecentTask`/`makeStoredNotificationSoundPreference` builders
there, per data-model.md's Test fixtures section.
