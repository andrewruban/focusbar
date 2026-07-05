---
id: T11
title: "Implement reconcile: validity gate + restore-by-state + backward clamp + emit-on-restore"
layer: "app"
deps: ["T3", "T7"]
acs: ["AC-10", "AC-10b", "AC-11", "AC-14"]
files_hint: ["Packages/FocusCore/Sources/FocusCore/Engine/TimerEngine.swift"]
owner: "Lib owner (FocusCore)"
estimate: "L"
status: "todo"
---

# T11 — Implement reconcile (the trust-critical restore contract, N1)

## Why

Derives from [spec §5 AC-10/10b/11/14](../spec.md), [sad §6 Flow 2/8](../sad.md), and the [public-api §3 restore table](../contracts/public-api.md). Purity is fixed by [ADR-0003](../adr/0003-embed-latched-settings-in-snapshot.md) (reconcile reads `snapshot.latched`, never live `AppSettings`, never `autoStartEnabled`). This is quality goal QG-1.

## What

`reconcile(_ snapshot:) -> FocusSession?` — a pure total function of `(snapshot, clock.now)`, **never throws**:

- **Validity gate (AC-14):** honour only when `schemaVersion == currentSchemaVersion`, `state` is a defined case, and durations are non-negative + representable; otherwise reset to `.idle` (no crash). A `capturedAt` **later than** `clock.now` is **not** a reset — apply the AC-11 clamp and preserve the session (N1 > future-timestamp reset).
- **Restore by source state** (`elapsed = max(0, clock.now − capturedAt)`, AC-11), per the §3 table: `focus` not-expired → reduced remaining; `focus` expired + overtime → `.overtime`; `focus` expired + overtime-off → clamp, **emit** `FocusSession` (`actual=planned`, tally++), `.awaitingNext`; `overtime` → keep counting up; `breakRunning` not-expired → reduced remaining; `breakRunning` expired → complete → `.awaitingNext(next: focus)`; `paused`/`awaitingNext`/`idle` → restored **unchanged** (time-invariant).
- Settle only the snapshot's own segment — **never** re-apply auto-start chaining across crossed boundaries (AC-10b).

## Definition of Done

- [ ] Each §3 restore row is covered by a unit test with `TestClock` + `makeSnapshot` (AC-10/10b).
- [ ] An invalid snapshot (bad version / undefined state / negative duration) resets to `.idle` without throwing (AC-14).
- [ ] A future `capturedAt` preserves the session (clamp, not reset) and yields no negative remaining/overtime (AC-11/14).
- [ ] The overtime-off focus-expiry path is the **only** one returning a non-nil `FocusSession` (AC-10, N1).
- [ ] Lint clean.

## Notes

- Reuse T7's shared zero-boundary + elapsed helpers so live and restored paths never differ by a tick.
- Same-file lane as T5–T10.
