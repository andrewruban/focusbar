---
id: T2
title: "SettingsStoring port protocol"
layer: "ports"
deps: []
acs: []
files_hint: ["Packages/FocusCore/Sources/FocusCore/Ports/SettingsStoring.swift"]
owner: "Tech Lead"
estimate: "S"
status: "todo"
---

# T2 — SettingsStoring port protocol

## Why

Derives from [sad.md §4](../sad.md) (decision 4: mirror `SessionStoring`/`SessionStore` exactly) and
[ADR-0003 (project-wide)](../../../adr/0003-persistence-swiftdata.md), which named `SettingsStoring`
as a port from day one.

## What

`Packages/FocusCore/Sources/FocusCore/Ports/SettingsStoring.swift` — a plain `async throws` protocol,
no events, no queue, mirroring `SessionStoring`'s shape:

```swift
public protocol SettingsStoring: Sendable {
    func loadSettings() async throws -> AppSettings?
    func saveSettings(_ settings: AppSettings) async throws
}
```

`nil` from `loadSettings()` means no row was ever written (first launch) — the same "fresh install"
meaning `SessionStoring.loadLiveSnapshot()` already gives a `nil`. A row that fails validation
throws (T3 defines the error type) rather than returning a silently-adopted bad value.

## Definition of Done

- [ ] Compiles in `FocusCore` with no `AppKit`/`SwiftData`/`Foundation`-persistence import.
- [ ] Protocol only — no implementation in this package (mirrors `Clock`/`SessionStoring`).
- [ ] lint + vet clean.

## Notes

This is new public surface in `FocusCore`, not a change to the frozen `TimerEngine`/`AppSettings`
contract (`docs/features/timer-core/contracts/public-api.md`) — adding a port is the same class of
addition `session-persistence` already made with `SessionStoring`.
