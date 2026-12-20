# Code Patch — Part 16

> **Version:** Month 6 (`v1.0.0`), unreleased · **Range:** `HEAD^..HEAD` · **Predecessor:** `part15`
> This part's code changes, archived as a raw diff alongside this file.

The patch is **not inlined here** — at 4288 lines it would drown the document. It lives at
[`diffs/code.diff`](diffs/code.diff); this file is the map to it.

## How to (re)generate

```bash
./scripts/reports/create-part-report.sh 16
```

The part maps exactly one committed development step. Re-running is rejected once the folder exists.

## What changed, per area

> Auto-filled at scaffold time from `git diff --shortstat`. Fill the last column.
> **Source total: 51 files changed, 3305 insertions(+), 74 deletions(-).**

| Area | Files | Lines | What it is |
|---|---:|---:|---|
| `Packages/FocusCore` | 0 | +0 / −0 | untouched — the public API stays frozen |
| `Packages/FocusData` | 0 | +0 / −0 | untouched |
| `App/FocusBar` | 23 | +1557 / −43 | the new `Shortcuts/` folder (the shortcut and its press filter, the pure interpreter, the registrar port and the `RegisterEventHotKey` adapter, the controller, the confirmation and its panel, the settings section, key labels, popover hints); the `.shortcut` origin and `segmentGeneration` on `SessionController`; the coordinator's `awaitWakeSettled()` and `beginWakeRealignment()`; the wake observer's synchronous delivery; the origin's consumers; the preferences key; the composition, reset and quit wiring |
| `App/FocusBarTests` | 28 | +1748 / −31 | new suites for every task, the composition flows, the privacy scan, the two budgets, the shortcut test doubles; existing suites adjusted for the new required wiring and the wired-window button count |
| `project.yml, Makefile` | 0 | +0 / −0 | no change — the feature is switched on in code (report §5.11) |

## Notable hunks

1. **`App/FocusBar/Shortcuts/ShortcutPressInterpreter.swift` — `ShortcutCommand.init?(_:)` and the
   two press rules.** Every command comes from `SessionAction.validActions(for:)`, and Stop and
   Convert to Break map to `nil`. This is ADR-0002: a shortcut cannot do what the popover does not
   offer.
2. **`App/FocusBar/Shortcuts/GlobalShortcutController.swift` — `handle(_:)`.** The order inside it
   carries three review findings: the wake wait first (F7 made its test able to fail), then the
   queued key-down bookkeeping, then the switch checked again (N1), and the deferred lapse applied
   on the way out (F5). `releaseAll()`'s `isTerminating` latch is F1.
3. **`App/FocusBar/Shortcuts/SystemHotKeyRegistrar.swift` — `claim(_:)`.** The only code that talks
   to the system service. Any failure is reported unavailable (AC-07); an enabled system shortcut
   on the same keys is a clash. `release(_:)` removes the event handler with the last combination
   (F9).
4. **`App/FocusBar/Session/SessionPersistenceCoordinator.swift` — `awaitWakeSettled()` and
   `beginWakeRealignment()`**, with **`App/FocusBar/System/AppLifecycleObserver.swift`**. The
   wake becomes pending inside the notification's own delivery (F4).
5. **`App/FocusBar/Session/SessionController.swift` — `StateChangeOrigin.shortcut`,
   `issuingFromShortcut(_:)`, `segmentGeneration`.** The changes beside the frozen engine. The
   generation's doc names the `reconcile` exception (F10).
6. **`App/FocusBar/FocusBarApp.swift` — `GlobalShortcutDependencies` and `terminate`.** No default
   for the system dependencies, so no test can claim the owner's real keys; the claim waits for the
   launch restore; the quit releases before any wait.
7. **`App/FocusBarTests/KeyPrivacyTests.swift`.** The structural half of AC-08: a scan of
   `App/FocusBar` for key monitors and event taps, with a test that proves the scan flags one.
8. **`App/FocusBarTests/Support/ViewTreeSearch.swift` — `globalShortcutsSectionButtons`.** The
   CI-only failure: the runner bridges the new switch to an `NSButton` and the development host does
   not, so the wired-window count is measured on the host instead of fixed.

## What the diff does *not* show

- **The review rounds.** Three rounds' fixes are folded into the single commit. The first versions
  are on `sdd/global-hotkeys`:
  - `SystemHotKeyRegistrar.releaseAll()`, deleted as dead code;
  - the wake observer's `Task` hop before the realignment began;
  - the lapse decided by the timer alone;
  - the "no shortcut during protected typing" wording.
- **The design artifacts.** `docs/features/global-hotkeys/` holds the spec, SAD, ADRs, tasks,
  test plan and review record. None of them is in the source patch.
- **`.github/workflows/ci.yml`.** The branch's three CI changes — one job instead of two,
  `make -k test`, the step printing the app bundle's `BENCH` lines — are outside the patch sequence.
- **`FocusBar.xcodeproj`.** It is generated from `project.yml`, which this part does not change.
