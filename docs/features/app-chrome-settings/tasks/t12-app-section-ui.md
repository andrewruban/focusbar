---
id: T12
title: "Add the App section, the reset alerts, and wire them into the settings window"
layer: "ui"
deps: ["T6", "T7", "T11"]
acs: ["AC-01", "AC-02", "AC-03", "AC-05", "AC-07", "AC-09", "AC-10", "AC-11", "AC-13", "AC-14", "AC-16"]
files_hint: ["App/FocusBar/AppChrome/AppChromeSectionView.swift", "App/FocusBar/Settings/SettingsView.swift", "App/FocusBar/FocusBarApp.swift", "App/FocusBarTests/AppChromeSectionTests.swift"]
owner: "Andrii R"
estimate: "M"
status: "done"
---

# T12 — Add the App section, the reset alerts, and wire them into the settings window

## Why

The section is the only UI of this feature (SAD §4, UI architecture).

## What

`AppChromeSectionView`: open at login with approval-needed text and action, Dock icon, the format picker with each narrower format's description; the separated "Reset local data…" button; the alerts. Composition wires `onWillShow` and the became-active refresh.

## Definition of Done

- [x] Confirmation alert: cancel is the default button and takes Return; counts shown with zeros
- [x] Each outcome shows its message
- [x] Section tested through its model, not by counting AppKit controls
- [x] Expected control counts in existing settings tests updated through `HostedToggleBridging`
- [x] `make vet && make test` green

## Notes

- From T5: with the Dock icon shown, a click on one of FocusBar's notifications activates the app.
  Mark that activation as FocusBar's own (as the menu-bar click is), or prove it never reaches
  `ActivationResponse` unmarked — otherwise it opens the settings window.

## Outcome

- `App/FocusBar/AppChrome/AppChromeSectionView.swift`: the "App" section — open at login (on only
  when macOS reports on; approval needed has its own text and an "Open Login Items Settings…"
  action), the Dock toggle, the format picker with what time only and icon only hide, and below a
  divider "Reset local data…". `AppChromeSection` carries its two models as one value.
- `App/FocusBar/AppChrome/LocalDataResetPrompt.swift`: `LocalDataResetPrompt.run()` asks
  `LocalDataReset`, shows the refusal or the confirmation, then the outcome; `ResetAlertPresenting`
  is the seam, `SystemResetAlerts` the `NSAlert`s (a sheet on the settings window when it is open).
- Finding: `NSAlert` gives a button titled "Cancel" Escape, not Return, even when it is added first
  — the first run of `confirmationAlertDefaultsToCancel` failed on it. Cancel's Return is now set
  explicitly; Reset has no key equivalent. With Return on Cancel, no button has Escape; since review
  2026-12-19 (finding 5) a key monitor installed while the confirmation is up turns a plain Escape
  into Cancel (`SystemResetAlerts.cancelsOnEscape`, tested with synthesized events). Whether the
  monitor sees Escape inside the alert's modal session is unverified on the real app.
- Composition (`AppComposition.wirePersistence`): a required `AppChromeDependencies` (preferences,
  login item, presentation) — production passes `UserDefaultsAppChromePreferences(.standard)`,
  `SystemLoginItem()` and `ApplicationPresentation(NSApp)` from `applicationDidFinishLaunching`, tests
  pass `.forTesting()`. A format change sets `menuBar.titleFormat`; a Dock change calls the new
  `SettingsWindowController.bringToFront()` (no `onWillShow`, no resync) after one main-actor hop;
  `onWillShow` and `applicationDidBecomeActive` call `refreshLoginItem()` (AC-04) — the latter only
  while the settings window is visible since review 2026-12-19, finding 4
  (`AppComposition.refreshLoginItemOnBecomingActive`): with the Dock icon on, a menu-bar click
  activates the app, and the popover open had gained a login-service query. `PersistenceWiring`
  returns the model, the reset and the prompt; `LaunchTail` the model.
- The T5 note: `NotificationManager.onResponse` runs on every notification response, before the
  action is dispatched; `AppComposition.markNotificationResponsesAsOwnActivations` points it at
  `MenuBarController.markOwnActivation()`, the mark a status-item click already sets. Because
  nothing orders a notification's response against `applicationDidBecomeActive`, the became-active
  decision now waits `AppComposition.activationSettleDelay` (250 ms). The marking is tested from
  `receiveTappedAction` onward; the ordering on a real notification click and the 250 ms are
  unmeasured — the test host cannot post one. Manual check deferred to ship.
- Existing counts: `CompositionEnrichmentSurfaceTests.wiredSettingsWindowReadsTheRealEnrichmentStore`
  stayed green after the section was added, for a wrong reason: on the development host (no
  checkbox bridging) the section's borderless "Reset local data…" button stood in for the seeded
  task's "×", so the poll could end before the history loaded. The section's buttons are now
  measured on the host (`HostedToggleBridging.appChromeSectionButtons`, the section hosted alone)
  and added to the expected count. `wiredSettingsWindowRendersTheNotificationSoundSection` now
  renders the Worklog and App sections on both sides, so only the Notifications & Sound section can
  make the difference it measures.
- Tests: `AppChromeSectionTests` (13). Gate: `make vet && make test` exit 0 — app bundle 882 tests, 881 passed, 1 skipped (pre-existing), no test-host restart.
- Six mutations, each run against `AppChromeSectionTests` and `CompositionEnrichmentSurfaceTests`,
  the files restored (`cmp` clean), each turned a test red: no format wiring →
  `formatChangeReachesTheMenuBar`; no `refreshLoginItem` in `onWillShow` →
  `showingTheWindowRereadsOpenAtLogin`; no `bringToFront` → `dockChangeBringsTheWindowForward`; no
  `onResponse` call → `notificationResponseMarksOwnActivation`; no Return on Cancel →
  `confirmationAlertDefaultsToCancel`; the section not handed to the window →
  `wiredSettingsWindowRendersTheNotificationSoundSection` and `wiredSettingsWindowReadsTheRealEnrichmentStore`.
- Review 2026-12-19, finding 6: `AppChromeSettingsModel.resetToFirstLaunch()` announces the Dock
  icon's removal (`onDockIconChange`) when it was shown, so the settings window the reset was
  confirmed from is brought back after the policy change. Finding 9: `bringToFront()` moved out of
  the middle of `pendingCloseCommit`'s doc comment.
- Review 2026-12-19 round 2: R2-2 — the Escape monitor acts only on events for the confirmation's
  own window; shown as a sheet, the confirmation is modal for the settings window only, and an
  Escape in the popover would have cancelled it unseen. R2-4 — becoming active with FocusBar's own
  menu-bar click mark set re-reads nothing, so the popover open stays at 0 login queries with the
  window open behind another app (`MenuBarController.hasRecentOwnClickMark`, read without spending
  it). Tests: `escapeCancelsTheConfirmation`, `becomingActiveRefreshesLoginOnlyWithTheWindowOpen`.
