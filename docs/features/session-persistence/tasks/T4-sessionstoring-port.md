---
id: T4
title: "SessionStoring port protocol"
layer: "ports"
deps: []
acs: []
files_hint: ["Packages/FocusCore/Sources/FocusCore/Ports/SessionStoring.swift"]
owner: "Tech Lead"
estimate: "S"
status: "todo"
---

# T4 — SessionStoring port protocol

## Why

Derives from [sad.md §5](../sad.md) ("this feature adds exactly one new port") and the existing
`Clock` precedent (`Packages/FocusCore/Sources/FocusCore/Ports/Clock.swift`) — a protocol in
`FocusCore/Ports/`, implemented by an adapter outside the core.

## What

Declare `SessionStoring` as a `Sendable` protocol in `Packages/FocusCore/Sources/FocusCore/Ports/`.
Surface (shape only — no implementation):

- Load the retained live snapshot (or `nil`/throws if unreadable).
- Upsert the live snapshot (used for a plain transition write).
- Append a completed `FocusSession` **and** advance the live snapshot in one call (the ADR-0002
  atomic operation — do not split into two protocol methods, or a caller could accidentally call them
  separately and reopen the window ADR-0002 closed).
- Query the completed-focus history for decode failures (feeds AC-05b).
- Read/write the four pending-notice flags.

No SwiftData, no Foundation persistence types in the signature — only `FocusCore` domain types
(`Snapshot`, `FocusSession`) and primitives.

## Definition of Done

- [ ] `SessionStoring.swift` compiles as part of `FocusCore` with zero new imports beyond what the
      package already uses.
- [ ] The protocol has no default implementation and is not `@testable`-only — it's the real contract
      `FocusData` (T5) and any test double both conform to.
- [ ] lint + vet clean.

## Notes

This task is pure interface — it unblocks T5 (the real implementation) and T6 (the coordinator,
buildable and testable against a mock conforming to this protocol) in parallel.
