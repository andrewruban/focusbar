# ADR 0002 — Module structure: SPM core packages + a thin app target

- **Status:** Accepted
- **Date:** 2026-07-03
- **Deciders:** FocusBar author (via `survey`)

## Context

The spec (`focusbar_v1_plan.md` §8, §12, R5) makes `TimerEngine` the highest-risk unit — a state machine
that must reconcile wall-clock time across sleep/wake/relaunch — and requires it to be "testable
headlessly with injected time." The stores must also be testable in isolation. Building everything inside
a single Xcode app target forces all tests through the app bundle: slow, coupled to AppKit, hard to run
headlessly.

## Decision

Split the code into **local Swift Package Manager packages for the core, plus a thin Xcode app target**:

- `Packages/FocusCore` — pure domain + logic: `FocusSession`/`AppSettings`/`FocusMode` models,
  `TimerEngine`, `StatsService`, `ExportManager`, and **ports** (`SessionStoring`, `SettingsStoring`,
  `Clock`, `Notifying`). No AppKit, no SwiftData.
- `Packages/FocusData` — SwiftData adapters implementing the storage ports.
- `App/FocusBar` (Xcode app target) — SwiftUI/AppKit UI, `MenuBarController`, `NotificationManager`,
  `HotkeyManager`, the floating widget, and composition root (`@main`) that injects concrete adapters
  into the core.

Dependency rule: **core depends on nothing app-specific; the app depends on the core.** Time is always
taken from the `Clock` port, never `Date()` in core.

## Consequences

- (+) `swift test` runs core logic fast and headless; `TimerEngine` gets an injected clock.
- (+) Clear boundaries; the floating-widget stretch stays isolated and cuttable.
- (−) Slightly more setup (package manifests, a composition root) than one target. Worth it for the
  reliability bet (N1).
- Reversing this (folding into one target) is a mechanical but real refactor — hence an ADR.
