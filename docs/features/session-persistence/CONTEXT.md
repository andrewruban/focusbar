# CONTEXT — session-persistence (feature-scoped glossary)

> Feature-scoped terms for `session-persistence`. Project-wide engine terms
> (`TimerEngine`, `Snapshot`, `FocusSession`, `reconcile`, `overtime`, `TimerState`) are
> canonical in `docs/features/timer-core/contracts/public-api.md` — this file only adds the
> persistence-layer terms and the roles the spec uses. Per-feature entries win on conflict.

## Glossary

- **Engineer** — the single local human user of FocusBar who runs focus sessions from the menu
  bar. The only human role (local, single-user, offline app). NOT an authenticated account —
  there is no login, no multi-tenant identity. Confused-with: a multi-user "user/admin" — there
  is none.
- **Live session** — the one in-progress timer at any moment (a running/paused focus, overtime,
  break, or an awaiting-next rest). Represented by the engine's `Snapshot`. At most one exists.
  NOT a completed record.
- **Live snapshot** — a serialized `Snapshot` of the live session, written to durable storage so
  the live session survives quit / crash / sleep. Exactly one is retained (the latest). NOT the
  history of finished sessions.
- **Restore** — on launch, reading the retained live snapshot and passing it through
  `engine.reconcile(snapshot)` to rebuild the correct current `TimerState` from wall-clock
  elapsed. The app-level act is: read → reconcile → apply → record any emitted record → queue the
  restore banner. Confused-with: `reconcile` — the engine's pure function that restore calls.
  Confused-with: **wake alignment** — the same read → reconcile → apply → record sequence run on
  sleep/wake, but **silent** (no banner), however often the Mac wakes (AC-02).
- **Completed-session record** — a durably stored `FocusSession` (planned / actual / overtime /
  optional title) emitted when a focus finishes. Append-only history; kept indefinitely. NOT the
  live snapshot. Break completions emit nothing, so they are never recorded.
- **Restore banner** — a dismissable in-popover confirmation shown after a successful restore of an
  in-progress session ("Resumed your focus session"). Because a menu-bar agent has no window at
  launch, it is **queued, not timed**: it waits for the Engineer's next popover open, clears once
  seen or dismissed, and survives a further relaunch if it was never shown — it is never discarded
  unseen. NOT an alert/modal; it does not block interaction and never force-opens the popover. The
  same delivery rule governs the unrestorable-state notice (AC-05) and the write-failure notice
  (AC-10).
- **Unrestorable state** — a retained live snapshot that fails the engine's validity gate
  (corrupt, or an incompatible schema version). Restore resets the live session to idle and shows
  a one-time notice. Completed-session records are **independent records** and are unaffected. NOTE:
  they are independent *records*, not a separate file — since `sad.md` ADR-0002 they share one
  transactional store so a completed focus and the snapshot advance commit together. The "unaffected"
  guarantee therefore holds at record level; damage to the store file itself is a known limit
  (`sad.md` §11).
- **Durable / durability** — a write survives process termination and OS sleep; achieved with
  atomic writes (no half-written file is ever read back). NOT crash-proof against disk failure.
