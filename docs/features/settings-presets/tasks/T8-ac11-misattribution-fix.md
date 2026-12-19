---
id: T8
title: "Correct the AC-11 history-open/migration-failure notice (misattribution fix)"
layer: "app"
deps: ["T7", "T1"]
acs: ["AC-11"]
files_hint: ["Packages/FocusCore/Sources/FocusCore/Ports/SessionStoring.swift", "App/FocusBar/Session/SessionPersistenceCoordinator.swift", "App/FocusBar/Popover/NoticeBannerView.swift", "App/FocusBarTests/SessionPersistenceCoordinatorTests.swift"]
owner: "Tech Lead"
estimate: "S"
status: "todo"
---

# T8 — Correct the AC-11 history-open/migration-failure notice

## Why

Derives from [spec §1 Traceability](../spec.md) and [AC-11](../spec.md): today
`SessionPersistenceCoordinator.markStoreNotDurable()` queues `.writeFailure` ("This session currently
can't be saved") when `FocusBarApp.makeStoreContainer` falls back to an in-memory container — a
container-open or migration failure misattributed as a session-write warning. AC-11 requires the
Engineer be told the **history** could not be opened and has **not been discarded**, distinct from
both `.writeFailure` and `.unrestorableState`/`.damagedHistory`. Flagged as accepted debt in
[sad.md §11](../sad.md), not yet fixed.

## What

- Add a new `PendingNotice` case (e.g. `.historyUnavailable`) to
  `Packages/FocusCore/Sources/FocusCore/Ports/SessionStoring.swift` — additive to this enum, not a
  change to the frozen `timer-core` contract.
- `markStoreNotDurable()` queues the new case instead of `.writeFailure`.
- `NoticeBannerView.text(for:)` gets distinct copy for the new case: the history could not be opened
  and has not been discarded; the app keeps running (a focus can start, the rhythm can be edited) but
  nothing new is durable until a future launch opens the store successfully.
- A migration (T1's `.lightweight` stage) that runs past the §6 NFR budget on launch is treated the
  same way: reported via this notice, never a silent indefinite hang.
  <!-- Not delivered by T8 (review round 3, H10): the open stayed unbounded until fix
  2026-12-19-store-open-unbounded, which bounds a hang at 10 s, not the §6 budget. -->

## Definition of Done

- [ ] Test: forcing `makeStoreContainer`'s in-memory fallback queues the new notice, not
      `.writeFailure`.
- [ ] Test: the new notice's text is asserted distinct from `.writeFailure`'s and from
      `.unrestorableState`'s/`.damagedHistory`'s.
- [ ] Test: after the fallback, a focus can still be started and a rhythm edit still applies in
      memory for that launch (AC-11's "does not block").
- [ ] lint + vet clean.

## Notes

Small, surgical fix — do not fold into T6/T7's write-path work; this corrects an existing code path
(`markStoreNotDurable`) that predates this feature. Depends on T1 only because the migration-timeout
case needs `SchemaV2`'s plan in place to exercise realistically; the misattribution fix itself does
not depend on the new schema.
