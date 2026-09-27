# Code Patch — Part 8

> **Version:** `v0.4.0` · **Range:** `HEAD^..HEAD` · **Predecessor:** `part7`
> This part's code changes, archived as a raw diff alongside this file.

The patch is **not inlined here** — at 11293 lines it would drown the document. It lives at
[`diffs/code.diff`](diffs/code.diff); this file is the map to it.

## How to (re)generate

```bash
./scripts/reports/create-part-report.sh 8
```

The part maps exactly one committed development step. Re-running is rejected once the folder exists.

## What changed, per area

> Auto-filled at scaffold time from `git diff --shortstat`. Fill the last column.
> **Source total: 62 files changed, 9025 insertions(+), 357 deletions(-).** The canonical patch also
> adds `scripts/check-test-run.sh` (+40), which `make test-app` calls; `code.diff` is scoped to the
> four areas below and so does not show it. The patch itself does.

| Area | Files | Lines | What it is |
|---|---:|---:|---|
| `Packages/FocusCore` | 2 | +87 / −13 | The one port change: `SessionStoring.updateSessionTitle` (required, no default) + `PendingNotice.enrichmentWriteFailure`; its conformance test |
| `Packages/FocusData` | 13 | +702 / −32 | `SchemaV3` (3 entities, `.lightweight` stage), `SessionEnrichmentStoring` + `SessionEnrichmentStore`, `SessionStore.updateSessionTitle`; schema, adapter, re-reconcile and latency tests |
| `App/FocusBar` | 16 | +2146 / −92 | `NotificationManager`, `SoundPlayer`, `NotePromptModel`/`NotePromptView`, autocomplete in `FocusPickerView`, Notifications & Sound settings, coordinator fan-out + enrichment writes, composition-root wiring |
| `App/FocusBarTests` | 30 | +6076 / −219 | 15 new files (13 suites + 2 support helpers): integration through the real wiring, staleness, observer fan-out, intent inheritance, autocomplete, settings history/mute; extensions to coordinator/composition suites |
| `project.yml, Makefile` | 1 | +14 / −1 | `make test-app` keeps its result bundle and fails a crashed-and-restarted test host (R18-G1) |

## Notable hunks

1. **`Packages/FocusCore/Sources/FocusCore/Ports/SessionStoring.swift`**: the only change to
   `FocusCore`. Read it for the comment where a protocol default used to be: that `{}` silently
   won witness selection and made AC-14's persisted intent a no-op for four review rounds (R4-F3).
2. **`App/FocusBar/Session/SessionPersistenceCoordinator.swift`, `attach(to:)`'s chained task**:
   ADR-0001's order (write, then fan out, then the intent writes) and why a reconcile never
   reaches the observers (AC-08).
3. **`SessionPersistenceCoordinator.performEnrichmentWrite`**: the fourth independent failure
   counter, and the durability check moved *before* the write (R4-F12).
4. **`App/FocusBar/Notifications/NotificationManager.swift`, `handleTappedAction` and
   `handleLiveCompletion`**: the stale-tap guard that took rounds 11–16 to close (R11-F5, R12-F8,
   R15-S1), and the per-attempt authorization read (AC-10).
5. **`App/FocusBar/Popover/FocusPickerView.swift`, `loadRecentTaskNames(from:forReloadID:)` and
   the `loadedForReloadID` condition in `body`**: the reload-id gate from rounds 19–21, closed by a
   real-app run.
6. **`App/FocusBar/Popover/NotePromptModel.swift`, `establishBoundaryIfNeeded`**: the upgrade
   boundary (R2-F2), including why it must run before `restore()` (AC-08), and the codebase's first
   `UserDefaults` use.
7. **`App/FocusBar/FocusBarApp.swift`, `wireNotificationAndSound`**: the delegate installation
   whose absence meant no tap could reach the app (F3).
8. **`Makefile` `test-app`**: the gate hole R18-G1 closed.

## What the diff does *not* show

- **The history.** This part is one squashed commit (`90262f6`) of a 113-commit branch
  (`sdd/session-flow` at `d568700`). Code rewritten across the 21 review rounds survives only in its
  final form. The per-round reasoning is in the doc comments and in
  `docs/features/session-flow/_review/`.
- **`scripts/check-test-run.sh`**, which is outside `code.diff`'s scope but inside the patch (see above).
- **Two branch changes deliberately not in this part:**
  - `main`'s internal report-tooling `Makefile` targets, never delivered as a part, so the squash is
    based on `8b3a98c`, where the preceding parts leave the tree;
  - the `.github/workflows/ci.yml` wiring of the same crash-restart check, since the sequence has
    never carried `ci.yml`.

  Every other source path is byte-identical to `sdd/session-flow` at `d568700`.
- **Docs, specs, ADRs, review records and the staged migration** under `docs/` are not source and
  are not in the patch.
- **`FocusBar.xcodeproj`** is generated from `project.yml` and not tracked.
