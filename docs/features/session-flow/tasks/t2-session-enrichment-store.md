---
id: T2
title: "Implement SessionEnrichmentStoring protocol + SessionEnrichmentStore adapter"
layer: "infra"
deps: ["T1"]
acs: []
files_hint: ["Packages/FocusData/Sources/FocusData/SessionEnrichmentStoring.swift", "Packages/FocusData/Sources/FocusData/SessionEnrichmentStore.swift"]
owner: "Andrii R"
estimate: "M"
status: "todo"
---

# T2 — Implement SessionEnrichmentStoring protocol + SessionEnrichmentStore adapter

## Why

Derives from [sad §4/§5, ADR-0002](../sad.md) — one new port + one new adapter, both in
`FocusData` (not `FocusCore/Ports/`), sharing the existing physical `ModelContainer`. The protocol
and its sole adapter are folded into one task per this feature's compile-coupled-pair rule (a
single-implementer protocol is never emitted standalone).

## What

`SessionEnrichmentStoring.swift`: the protocol (`attachNote`, `noteResolutionStatus`,
`recentTaskNames`/`recordTaskName`/`removeTaskName`, `loadSoundMuted`/`saveSoundMuted`) — see the
sketch in [the staged migration](../migrations/01_add_sessionenrichment.up.swift).
`SessionEnrichmentStore.swift`: an `actor` adapter implementing it against the three `SchemaV3`
models, resolving its `ModelContainer` the same way `SessionStore`/`SettingsStore` do (via
`AppComposition.resolveLaunchStores`) — never a second container.

## Definition of Done

- [ ] `recordTaskName` case-insensitively dedupes (bump-to-most-recent) and evicts
      least-recently-used past 20 entries
- [ ] `attachNote` writes to `StoredSessionNote` in a write path structurally independent of
      `SessionStore.recordCompletedFocus`'s own upsert (AC-13's survive-re-reconcile guarantee)
- [ ] `loadSoundMuted`/`saveSoundMuted` round-trip against the singleton row
- [ ] lint + vet clean

## Notes

Shares the physical container with `SessionStore`/`SettingsStore` — do not construct a second
`ModelContainer` anywhere in this task.
