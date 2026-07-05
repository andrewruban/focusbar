---
id: T6
title: "Implement start and cancel commands with the input + illegal-transition guards"
layer: "app"
deps: ["T5"]
acs: ["AC-01", "AC-07", "AC-08", "AC-18", "AC-19"]
files_hint: ["Packages/FocusCore/Sources/FocusCore/Engine/TimerEngine.swift"]
owner: "Lib owner (FocusCore)"
estimate: "M"
status: "todo"
---

# T6 — Implement start and cancel

## Why

Derives from [spec §5 AC-01/07/18/19](../spec.md), [sad §6 Flow 1/5/7](../sad.md), and the [public-api §2.1 per-command table](../contracts/public-api.md). Error model per [ADR-0005](../adr/0005-illegal-transition-noop-invalid-input-error.md).

## What

On `TimerEngine`:

- `start(settings:title:) throws` — valid only from `.idle`: latch the five settings, capture the optional opaque `title`, enter `.focus(remaining: focusDuration)`, and seed live settings. Throws `TimerError.nonPositiveFocusDuration` when `focusDuration ≤ 0` (AC-07). Issued from any non-idle state → silent no-op (AC-08).
- `cancel()` — valid from `.focus`/`.overtime`/`.breakRunning`/`.paused`/`.awaitingNext`: return to `.idle`, reset the long-break tally to 0, and **discard the current segment without recording** (no `FocusSession` — distinct from `endFocus`) (AC-18).

## Definition of Done

- [ ] `start` from `.idle` enters `.focus` with the chosen remaining and captured title (AC-01/19).
- [ ] `start` with duration ≤ 0 throws `nonPositiveFocusDuration` and stays `.idle` (AC-07).
- [ ] `start` from a running/paused state is a no-op; `cancel` returns to `.idle`, resets the tally, emits nothing (AC-08/18).
- [ ] Lint clean.

## Notes

- Title is immutable for the session's life — expose **no** rename command (AC-19).
- Same-file lane as T5/T7–T11.
