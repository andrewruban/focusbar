## Summary

Ships `timer-core` — FocusBar's headless, pure-reducer timer engine (`Packages/FocusCore`). It drives
the full `focus → overtime → break → focus` pomodoro loop with pause/resume, treats overtime as a
first-class up-counting state (no hard-stop at zero), records each focus as three separate values
(planned / actual / overtime), and deterministically reconciles state from a snapshot + the current
time so a session survives quit and sleep/wake (N1 — never lose a session). Spec:
`docs/features/timer-core/spec.md`.

## Acceptance criteria

- AC-01 — start begins an active focus counting down ✓
- AC-02 — overtime on: reaching zero enters a distinct up-counting overtime state ✓
- AC-03 — overtime off: completes at zero, emits the focus record, rests in `awaitingNext` ✓
- AC-04 — long break offered after the configured number of zero-reaching focuses ✓
- AC-05 — auto-start off: waits in `awaitingNext` until the Engineer starts the next segment ✓
- AC-06 / AC-20 — pause/resume (focus + break) preserves remaining exactly ✓
- AC-07 — non-positive focus duration refused at every focus entry; stays idle ✓
- AC-08 — illegal transitions (resume when idle, start when not idle) are no-ops ✓
- AC-09 — planned/actual/overtime captured as three non-negative, non-overlapping values ✓
- AC-10 / AC-10b — relaunch + sleep/wake reconciliation across all source states ✓
- AC-11 — backward-clock elapsed clamped to zero in both tick and reconcile ✓
- AC-12 — break completion is a pure transition, emits no record ✓
- AC-13 / AC-16 — convert-to-break (bypasses `awaitingNext`) / finish-overtime (rests) ✓
- AC-14 — snapshot validity gate: reset-to-idle on a corrupt snapshot, no crash ✓
- AC-15 — auto-start on chains straight to the next segment ✓
- AC-17 — early end records a partial, does not count the tally, is not an auto-start boundary ✓
- AC-18 — cancel returns to idle, resets the tally, discards without recording ✓
- AC-19 — optional immutable task title captured at start, attached to the record ✓

## Design

- Spec: `docs/features/timer-core/spec.md`
- Decisions: `docs/features/timer-core/adr/` (0001 host-driven pure reducer · 0002 overtime as a
  distinct state · 0003 embed latched settings in snapshot · 0004 engine owns snapshot type ·
  0005 illegal-transition no-op / invalid-input error)
- Data model: `docs/features/timer-core/data-model.md`
- Public API: `docs/features/timer-core/contracts/public-api.md`
- Changelog: `docs/features/timer-core/changelog.md`

## Tasks (commits)

```
8fa92ac…c61a877  feat(timer-core): value types → Clock port → engine skeleton → start/cancel →
                 tick → pause/resume → overtime terminals → cycle sequencing → reconcile → KPI suites
+ review fixes:  title-on-restore (AC-19 across relaunch) + deterministic reconcile session id (§7)
```

## Verification

- Unit: `make test` → **82 tests in 14 suites, all pass**.
- Integration: n/a — pure in-memory `library-sdk`, no external surface.
- Lint + vet: `make vet` → clean build.
- Ran the feature: drove the real engine through 6 critical ACs via its public API (not just
  tests): AC-01 (start→countdown), AC-02 (overtime up-count), AC-03 (overtime-off emit + awaitingNext),
  AC-06 (pause span excluded), AC-07 (non-positive refused), AC-10 (relaunch past deadline emits the
  session, title kept) — all observed as specified.

## Operational notes

- Migration: none — no persistence in this feature; the engine only emits a serializable `Snapshot`.
- Feature flag / config: none. Defaults: overtime **on**, auto-start **off**.
- Rollback: pure library addition, no wired consumers — revert the branch to back out.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
