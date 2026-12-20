# Code Patch — Part 17

> **Version:** Month 6 (`v1.0.0`), unreleased · **Range:** `HEAD^..HEAD` · **Predecessor:** `part16`
> This part's code changes, archived as a raw diff alongside this file.

The patch is **not inlined here** — at 3770 lines it would drown the document. It lives at
[`diffs/code.diff`](diffs/code.diff); this file is the map to it.

## How to (re)generate

```bash
./scripts/reports/create-part-report.sh 17
```

The part maps exactly one committed development step. Re-running is rejected once the folder exists.

## What changed, per area

> Auto-filled at scaffold time from `git diff --shortstat`. Fill the last column.
> **Source total: 36 files changed, 3144 insertions(+), 39 deletions(-).**

| Area | Files | Lines | What it is |
|---|---:|---:|---|
| `Packages/FocusCore` | 0 | +0 / −0 | untouched — the public API stays frozen |
| `Packages/FocusData` | 3 | +112 / −0 | one read-only method on the reset port, `LocalDataResetting.holdsAnyRecord()`, and its `LocalDataStore` implementation (every kind of the current schema but the live snapshot, one row each); its test over real on-disk stores. No schema change |
| `App/FocusBar` | 12 | +967 / −16 | the new `Onboarding/` folder (the first-launch rule, the presenter, the model, the page, the window); the welcome record and the preference presence check; the coordinator's `holdsAnyRecord()`; the notification row's state and request; the activation target; the reset prompt's callback; the login-message hand-over; the composition |
| `App/FocusBarTests` | 21 | +2065 / −23 | new suites for every task, the composition flows over an on-disk store, the two launch budgets, the welcome test rig; existing suites adjusted for the new required parameters, and `AppChromeFlowTests` awaiting the launch's welcome decision |
| `project.yml, Makefile` | 0 | +0 / −0 | no change — the new files sit under the existing source roots `App/FocusBar` and `App/FocusBarTests`, which XcodeGen enumerates at generation time; the feature is switched on in code (report §5.11) |

## Notable hunks

1. **`App/FocusBar/Onboarding/FirstLaunchDecision.swift` — `FirstLaunchDecision.showsWelcome` and
   `StoredDataFact`.** The rule of ADR-0001 in four facts. "Could not tell" (`.unreachable`) and
   "not read" (`.notRead`, review F4) never read as "nothing stored", so a launch with no reachable
   store never shows the welcome.
2. **`App/FocusBar/Onboarding/WelcomePresenter.swift` — `gatherFacts()` and `end(_:)`.** The cheap
   facts first, the store only when the rule says they leave it open (F4). The welcome record is
   written on every ending and on none else, so a quit with the welcome open records nothing.
3. **`App/FocusBar/Onboarding/WelcomeModel.swift` — `start()`, `applyOpenAtLogin`, and the
   notification tickets.** Start writes only choices that differ from the opening snapshot (ADR-0003,
   spec AC-12); open at login is asked of macOS only if the switch also differs from what macOS
   reports at Start (AC-05). The tickets and the in-flight guard are review findings N1, N3 and N4.
4. **`App/FocusBar/Onboarding/WelcomeWindowController.swift` — `WelcomeWindow.performKeyEquivalent`.**
   The `isKeyForKeys` guard is the review's one major finding (F1): a Return in a key settings window
   must not start the welcome.
5. **`Packages/FocusData/Sources/FocusData/LocalDataStore.swift` — `holdsAnyRecord()`.** The one
   change to a shared package: a read capped at one row per kind, over the reset's own kind list.
6. **`App/FocusBar/AppChrome/AppPresentation.swift` — `ActivationResponse.target(for:_:)`.** While the
   welcome is open it takes the settings window's place on every route that would have brought that
   window forward; closed, the old rule exactly (ADR-0004).
7. **`App/FocusBar/FocusBarApp.swift` — `WelcomeDependencies` and the `welcomeOffered` task.** No
   default for the window and the permission, so no test can put a window in front of the owner's
   apps; the offer waits for the shortcut claim, which waits for the restore.
8. **`App/FocusBarTests/AppChromeFlowTests.swift` — `popoverOpenAddsNoWork`.** The one existing test
   the feature broke: the welcome's opening snapshot reads open at login once at launch. The test
   now awaits the launch's welcome decision before counting; its budget is unchanged.

## What the diff does *not* show

- **The review rounds.** Four rounds' fixes are folded into the single commit. The first versions
  are on `sdd/first-run-onboarding`:
  - `WelcomeWindow` handling Return whatever window was key;
  - `gatherFacts()` awaiting the store read before the cheap facts;
  - the notifications row read once at opening, then a write counter, before the tickets.
- **The design artifacts.** `docs/features/first-run-onboarding/` holds the spec, SAD, ADRs,
  `CONTEXT.md`, tasks, test plan and review record. None of them is in the source patch.
- **The user guide**, `docs/user-guide/first-launch.md`, with the clean-account checks still to run.
- **`FocusBar.xcodeproj`.** It is generated from `project.yml`, which this part does not change.
