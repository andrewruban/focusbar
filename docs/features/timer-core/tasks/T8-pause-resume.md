---
id: T8
title: "Implement pause and resume for focus and break"
layer: "app"
deps: ["T5"]
acs: ["AC-06", "AC-08", "AC-20"]
files_hint: ["Packages/FocusCore/Sources/FocusCore/Engine/TimerEngine.swift"]
owner: "Lib owner (FocusCore)"
estimate: "S"
status: "todo"
---

# T8 — Implement pause and resume

## Why

Derives from [spec §5 AC-06/20](../spec.md), [sad §6 Flow 3](../sad.md), and the [public-api §2.1 `pause`/`resume` rows](../contracts/public-api.md).

## What

On `TimerEngine`:

- `pause()` — valid from `.focus`/`.breakRunning`: freeze the current remaining into `.paused(Paused(segment:remaining:))`. **Not** reachable from `.overtime` (spec §8 OQ1 resolved — no pause in overtime).
- `resume()` — valid from `.paused`: restore the exact prior `.focus`/`.breakRunning` from the frozen remaining via `Paused.segment`. No-op from `.idle` (AC-08).

`paused` is **time-invariant** — an advanced clock while paused is ignored.

## Definition of Done

- [ ] Pause → advance the clock → resume restores the **exact** pre-pause remaining, no time lost (AC-06 focus, AC-20 break).
- [ ] `resume` from `.idle` is a no-op (AC-08).
- [ ] Lint clean.

## Notes

- Logically parallel with T7 (both depend only on T5) but shares `TimerEngine.swift` → serialized in the same file lane by `implement`.
- The time-invariance here is the live-path mirror of the AC-10b paused-snapshot restore (T11).
