# FocusBar — Technical Report — Part 17

> **Milestone:** Month 6 of the roadmap (`v1.0.0`), not released — listed under `[Unreleased]` in
> `CHANGELOG.md` · **Status:** REVIEWED, READY TO SHIP — PR #2 open (stacked on PR #1), not merged.
> No test of this feature failed on its CI run; the run was red on an earlier part's flaky reset
> budget only (see §6, §9)
> **Feature:** `first-run-onboarding` · **Size:** M · **Surface:** `desktop-app` — one welcome window
> on a first launch, its four choices and the notifications button, the routing of activations to
> it, its return after Reset local data
> **Head:** `30b2848` — the feature's source as one committed step, taken from
> `sdd/first-run-onboarding` at `90cd0a7` onto `679112b` · **Feature range:** `HEAD^..HEAD`
> This single file **is** this part's report — narrative + the curated key source code inline. Parts
> are numbered per shipped feature/release, not keyed to calendar time — see
> `docs/conventions/part-reports.md`.

---

## 1. Executive summary

On a first launch FocusBar now opens one window of its own, the welcome. Before this, a first launch
showed only a small item in the menu bar, which macOS may hide behind the camera notch. The welcome
opens in front of other apps once the launch restore has returned, and offers:

1. **Where FocusBar lives**, and three ways back if the menu-bar item cannot be seen: the Dock icon,
   the global shortcuts, or opening FocusBar again from Finder, Launchpad or Spotlight.
2. **Four choices.** A preset (Classic, Deep Work, Sprint; Deep Work selected), the Dock icon (off),
   open at login (as macOS reports it), the global shortcuts (on, both combinations named, an
   unavailable one with its reason).
3. **A notifications button.** It asks macOS for permission at once, through the same one-shot
   request a focus start spends, then shows macOS's answer. Without the button the welcome asks
   nothing.
4. **Start (Return) and Skip (Escape).** Start applies only the choices whose value differs from
   what the welcome showed when it opened. Skip, Escape and closing the window apply nothing.

A choice that did not take effect — a rhythm that could not be saved, open at login refused or
waiting for approval — opens the settings window, which says why. Every ending records the welcome
as finished; a quit with it open records nothing. It never opens for an Engineer with any local
data, so an upgrade from `v0.6.0` changes nothing. A successful Reset local data brings it back once
the outcome message is dismissed. While it is open, every route that would bring the settings
window forward brings the welcome forward instead.

**36 files, +3144 / −39: +995 / −16 in production code (14 files), +2149 / −23 in tests (22
files).** `FocusCore` is untouched. `FocusData` gains one read on the reset port,
`holdsAnyRecord()`, with no schema change. One new preference key, no new entitlement.

**How it's proven:**

- 13 acceptance criteria, each traced to code and a test (§3). Keyboard reach, VoiceOver and the
  delegate's Dock and app-switcher routes are covered only by manual checks, which have not run.
- The first-launch rule is a pure function, tested over all 32 combinations of its facts.
- Launch budgets, measured in the test host through the composed launch over an on-disk store:
  on the CI runner, the decision not to show the welcome p95 **0.16 ms** (budget 20 ms). The
  welcome was shown **1.86 ms** after the restore returned (budget 1 s), and every changed choice
  was in effect **4.33 ms** after Start (budget 1 s). Run 50636579606 (§6).
- Four clean-context review rounds: **PASS**. Round 1 found 6 issues (1 major); rounds 2–4 found 4
  nits in the fixes. Five fixes (F1, F4, N1, N3, N4) each have a test that fails without them, shown
  by a mutation run; F3's test has no recorded red run (§6, §7).
- `make vet && make test` at `30b2848`: exit 0. FocusCore 89, FocusData 90, app bundle 1085 (1084
  passed, 1 skipped). On both of PR #2's CI runs (50636579606 on `07e5884`, 50638134321 on
  `6e65af2`), every test of this feature passed. Both failed only on the two 2 s reset budgets of
  `app-chrome-settings`, which the public repository's runner does not always meet (§6, §11).

**What it does not prove:** none of it was seen in the running app. A real first launch, the window
taking focus over other apps, Tab and VoiceOver, macOS's own permission and login prompts, the Dock
and app-switcher routes, and the upgrade from `v0.6.0` on a real install are all owed a manual pass
(§8).

---

## 2. Product goal & the problem

The roadmap's Month 6 is the `v1.0.0` milestone, and this is its third slice: first-run onboarding
(plan F16/R22 — one short screen, a preset and a few toggles, skippable in one action, never shown
again). The slicing and every decision below were taken under the owner's standing instruction to
take the recommended option, so they are the author's choices, not owner decisions. The spec, the
SAD and the review record mark them so.

What made it more than a window:

- **Who is new.** An Engineer upgrading from `v0.6.0` has no record of a welcome either. Taking them
  for a new user would overwrite their rhythm with a preset. A launch whose store cannot be opened
  looks empty too, and would show the welcome every time. So "first launch" had to be a rule over
  facts: no stored record, no session restored, no preference the Engineer saved (even one saved at
  its default), no welcome record — and a store that could be read.
- **Writing back only what was changed.** The settings window can be open beside the welcome. A
  Start that wrote all four choices would undo a change the Engineer just made there, or in System
  Settings. Start compares each choice with the snapshot taken at opening and writes only those
  that differ.
- **Consent.** Open at login is turned on only by the switch and Start, never by Skip or a launch
  (App Review 2.4.5(iii)). The notification prompt appears only when the Engineer presses the
  button. Waiting for approval counts as on for the switch, but is not presented as done.
- **A menu-bar app's window gets lost.** An agent app's window opens behind the app the Engineer was
  in. The welcome activates the app when it shows, and every route back to FocusBar brings it
  forward while it is open.
- **No hide-the-menu-bar toggle.** R22's "show in menu bar" toggle was dropped: with the Dock icon
  off it would leave FocusBar running with nothing on screen. The Dock icon is offered instead.

---

## 3. Feature overview — acceptance criteria delivered

| AC | Outcome | Where |
|----|---------|-------|
| **AC-01** | On a first launch, once the restore has returned, the welcome opens in front with the keyboard focus, showing where FocusBar lives, the three presets, the Dock icon, open at login as macOS reports it (approval needed named), the global shortcuts, the notifications row, Start and Skip | `WelcomePresenter.offerAtLaunch`, `WelcomeWindowController.show`, `WelcomeView`, `WelcomeModel.init` |
| **AC-02** | Start applies only the choices changed against the opening snapshot — the preset's four numbers under next-segment application, the Dock icon, the shortcuts, open at login — then records the welcome finished; nothing else opens when everything took effect | `WelcomeModel.start`, `WelcomePresenter.end` |
| **AC-03** | Skip, Escape or closing the window records the welcome finished and changes nothing; macOS is asked nothing | `WelcomeModel.skip`, `WelcomeWindow.cancelOperation`, `WelcomeWindowController.windowShouldClose` |
| **AC-04** | The button asks macOS at once through the launch's one-shot request and shows the answer; without it the welcome asks nothing and a popover focus still asks; an answer macOS already has is shown with no button | `NotificationManager.requestPermissionFromWelcome`, `WelcomeModel.allowNotifications` / `loadNotificationState`, `WelcomeWindowController.windowDidBecomeKey` |
| **AC-05** | Open at login is asked of macOS only if the switch differs both from the opening state and from macOS's state at Start; approval needed or a refusal opens the settings window with the reason | `WelcomeModel.applyOpenAtLogin`, `WelcomePresenter.end`, `AppChromeSettingsModel.presentLoginItemMessage` |
| **AC-06** | The welcome opens only on a first launch; never with a welcome record, any local data, or an unreachable store; a quit with it open records nothing | `FirstLaunchDecision`, `WelcomePresenter.gatherFacts`, `SessionPersistenceCoordinator.holdsAnyRecord`, `LocalDataStore.holdsAnyRecord`, `FocusBarPreferenceKeys.engineerPreferenceKeys` |
| **AC-07** | A rhythm that cannot be saved runs for this launch; the other choices apply; the welcome is still recorded (preferences domain); the settings window opens saying so | `WelcomeStartOutcome.rhythmNotSaved`, `WelcomePresenter.end`, the record in `AppChromePreferenceStoring` |
| **AC-08** | While the welcome is open, a reopen and a Dock-shown switch-in bring it forward instead of the settings window; the menu-bar click and ⌘, behave as usual | `ActivationResponse.target(for:_:)`, `AppComposition.handleActivation`, `AppComposition.welcomeForward` |
| **AC-09** | While a session is in progress the welcome says a new preset applies from the next segment, following the timer; Start keeps the running segment's length | `WelcomeModel.showsNextSegmentLine`, the settings commit path |
| **AC-10** | A successful reset brings a fresh welcome over the defaults once its message is dismissed; a failed or refused reset does not | `LocalDataResetPrompt.onResetDone`, `WelcomePresenter.showAfterReset` |
| **AC-11** | The welcome names an unavailable combination as the settings window does; its switch is the same global-shortcuts setting | `WelcomeModel.shortcutRows`, `GlobalShortcutsSettingsModel` |
| **AC-12** | A setting changed in the settings window meanwhile keeps its value unless the welcome changed the same choice; a welcome preset replaces unsaved rhythm edits in the open window | `WelcomeModel.start` (compares against `opening`), `WelcomeModel.commit` → `SettingsFormModel.selectPreset` |
| **AC-13** | An upgrader with any local data sees no welcome, and the rhythm, Dock icon and open at login stay as they were | `FirstLaunchDecision` over `LocalDataStore.holdsAnyRecord` and the presence check |

---

## 4. Architecture & key decisions

Five ADRs, each in one line of consequence:

- **ADR-0001:** a first launch is decided after the launch restore, by a pure rule over four facts:
  what the store holds, whether a session was restored, whether any Engineer preference is present,
  and the welcome record. Open at login is deliberately not a fact: macOS holds it, not local data.
  "Could not tell" (`.unreachable`) never reads as "nothing stored", so a launch with no reachable
  store never shows the welcome.
- **ADR-0002:** the welcome record lives in the preferences domain beside the Dock and format
  choices. A welcome ended in a launch whose rhythm could not be saved is still recorded, and Reset
  local data clears it with the other keys, which brings the welcome back.
- **ADR-0003:** Start applies only the choices that differ from the snapshot taken at opening, and
  applies them through the owners the settings window already drives (`SettingsFormModel`, the
  settings commit, `AppChromeSettingsModel`, `GlobalShortcutsSettingsModel`). So each choice is the
  same setting by construction, and the store is still reached only through the coordinator.
- **ADR-0004:** one `WelcomePresenter` decides when the welcome shows, writes its record, and is
  where activations go while it is open. `ActivationResponse.target` replaces the settings window
  with the welcome on every route that would have brought that window forward. Accepted cost (F2):
  with the Dock icon shown, a click on an already visible FocusBar window also brings the welcome
  forward.
- **ADR-0005:** the button asks through `NotificationManager.requestPermissionIfNeeded()`, the
  one-shot a focus start spends, so a launch asks macOS at most once, whichever comes first.

**Boundaries held:**

- `Packages/FocusCore` is untouched: `git diff 679112b 30b2848 --stat -- Packages/FocusCore` is
  empty.
- No store access bypasses `SessionPersistenceCoordinator`. The one store read
  (`holdsAnyRecord()`) goes through it, on `LocalDataStore`'s actor, off the main thread. The
  rhythm is written through `AppComposition.settingsCommit`, the settings window's own path.
- `FocusData` gains one read-only method on the existing reset port, `LocalDataResetting`. Its
  only caller is the coordinator.

```
 launch restore returns ──▶ shortcut claim ──▶ WelcomePresenter.offerAtLaunch()
                                                  │ gatherFacts(): cheap facts first
                                                  │   restored timer idle? Engineer preference?
                                                  │   welcome record?  (preferences domain)
                                                  │ only if those leave it open:
                                                  │   coordinator.holdsAnyRecord() ──▶ LocalDataStore
                                                  ▼   (throws when the store is not durable)
                                          FirstLaunchDecision.showsWelcome  (pure)
                                                  │ yes
                                                  ▼
                       WelcomeModel (opening snapshot) ◀──▶ WelcomeView in WelcomeWindowController
                         │ Start: only changed choices         │ Return / Escape / close
                         ▼                                      ▼
   settingsCommit · AppChromeSettingsModel ·           WelcomePresenter.end: record finished,
   GlobalShortcutsSettingsModel · login item            close; settings window if not in effect

 activation (reopen / switch-in) ──▶ ActivationResponse.target ──▶ .welcome while open, else .settings
 Reset local data done, message dismissed ──▶ LocalDataResetPrompt.onResetDone ──▶ showAfterReset()
```

---

## 5. Code — curated key sources

> **Coverage — read this before assuming you're seeing everything.** **1460 embedded lines**,
> counted inside the fenced code blocks below, including the one-line path comment that heads each
> of the 14 Swift blocks. The patch changes **3183 lines** (+3144 / −39).
> **1011** of them are production code (+995 / −16), the rest tests. Every changed production file
> is shown — the new files under `App/FocusBar/Onboarding/` in full, every other production change
> as its diff — so the production side is shown entirely. The test side is excerpted: nine tests
> from seven files, 192 embedded lines against 2172 changed test lines.
>
> **Not shown:**
> - the test doubles and rigs (`WelcomeTestRig`, `AppChromeTestDoubles`, `LocalDataResetTestDoubles`,
>   `CompositionTestWiring`);
> - the adjustments to existing suites for the new required parameters (`AppChromeFlowTests`,
>   `AppChromeSectionTests`, `CompositionPersistenceTests`, `MenuBarAppChromeTests` and others);
> - the other tests of the seven excerpted files, and the five other new test files
>   (`FirstLaunchRecordReadTests`, `LocalDataResetPromptCallbackTests`,
>   `NotificationManagerWelcomeTests`, `WelcomeModelTests`, `WelcomeViewTests`).
>
> **The complete diff is archived** at [`../diffs/code.diff`](../diffs/code.diff), mapped in
> [`../15-patch.md`](../15-patch.md).

### 5.1 The rule — a first launch is no trace at all, in a launch that can tell

`App/FocusBar/Onboarding/FirstLaunchDecision.swift`, in full. `StoredDataFact` is not a `Bool`
because "nothing stored" and "could not tell" must not look alike. `.notRead` is the review's F4: the
store is not read when a cheaper fact already decides.

```swift
// App/FocusBar/Onboarding/FirstLaunchDecision.swift
import Foundation

/// What the stored data says at a launch, for the first-launch decision (first-run-onboarding
/// ADR-0001). Not a `Bool`: "nothing stored" and "could not tell" must not look alike, or a launch
/// whose store cannot be opened would show the welcome every time (spec AC-06).
enum StoredDataFact: Equatable, Sendable {
    /// Not read: a cheaper fact — the welcome record, an Engineer preference, a restored session —
    /// already keeps the welcome shut (SAD §6, "A launch that is not a first launch").
    case notRead
    /// Stored data is not reachable this launch — the store fell back to memory, or the read threw.
    case unreachable
    /// The store holds no row of any kind except the live snapshot, which every quit writes.
    case holdsNoRecord
    /// The store holds a recorded session, a note, a recent task name, the rhythm, or the sound or
    /// worklog preference — anything the Engineer recorded or changed.
    case holdsARecord
}

/// Everything the first-launch decision reads, gathered after the launch restore has returned
/// (ADR-0001). Open at login is deliberately absent: macOS holds it, not local data, so an Engineer
/// whose only trace is open at login on is on a first launch (spec AC-06's last sentence) — a fact
/// the rule cannot consult is one it cannot get wrong.
struct FirstLaunchFacts: Equatable, Sendable {
    var storedData: StoredDataFact
    /// The restore left the timer idle: no session — running, paused, overtime, a break or resting
    /// between segments — was restored.
    var restoredTimerIsIdle: Bool
    /// `AppChromePreferenceStoring.holdsAnyEngineerPreference`: a preference saved before, even at
    /// its default value; FocusBar's own bookkeeping excluded.
    var holdsAnyEngineerPreference: Bool
    /// `AppChromePreferenceStoring.welcomeFinished` — Start, Skip or closing ended the welcome before.
    var welcomeFinished: Bool
}

/// The rule of ADR-0001, pure so every combination is a unit test
/// (`FirstLaunchDecisionTests.exactlyOneCombinationShowsTheWelcome`).
enum FirstLaunchDecision {
    /// A first launch is a launch with no trace of the Engineer at all, in a launch that can tell.
    static func showsWelcome(_ facts: FirstLaunchFacts) -> Bool {
        facts.storedData == .holdsNoRecord
            && facts.restoredTimerIsIdle
            && !facts.holdsAnyEngineerPreference
            && !facts.welcomeFinished
    }
}
```

### 5.2 The stored half — one read through the coordinator

The change to the shared `FocusData` package, in full: one read-only method on the reset port and
its implementation. The live snapshot is left out because every quit writes an idle one. The kind
list is the reset's own, so a kind added by a later schema is counted without this file changing.

```diff
diff --git a/Packages/FocusData/Sources/FocusData/LocalDataResetting.swift b/Packages/FocusData/Sources/FocusData/LocalDataResetting.swift
index f3a17e4..2d782d2 100644
--- a/Packages/FocusData/Sources/FocusData/LocalDataResetting.swift
+++ b/Packages/FocusData/Sources/FocusData/LocalDataResetting.swift
@@ -29,4 +29,13 @@ public protocol LocalDataResetting: Sendable {
     /// Removes every row of every kind of the current schema, all-or-nothing: either the call
     /// returns and nothing is left, or it throws and nothing was removed.
     func removeAllLocalData() async throws
+
+    /// Whether any row of any kind of the current schema other than the live snapshot exists — the
+    /// stored half of "a first launch" (first-run-onboarding ADR-0001). The live snapshot is left
+    /// out because every quit writes an idle one (`flushBeforeExit`), so its presence says nothing
+    /// about the Engineer; any other row — a session, a note, a recent task name, the rhythm, the
+    /// sound or worklog preference, even one saved back to its default — does (spec AC-06).
+    /// Read-only. Same holder rule as the rest of this port: the coordinator's
+    /// `holdsAnyRecord()` is the only caller.
+    func holdsAnyRecord() async throws -> Bool
 }
```

```diff
diff --git a/Packages/FocusData/Sources/FocusData/LocalDataStore.swift b/Packages/FocusData/Sources/FocusData/LocalDataStore.swift
index 7d23949..a142ada 100644
--- a/Packages/FocusData/Sources/FocusData/LocalDataStore.swift
+++ b/Packages/FocusData/Sources/FocusData/LocalDataStore.swift
@@ -36,6 +36,25 @@ public actor LocalDataStore: LocalDataResetting {
         )
     }
 
+    /// The reset's own kind list less the live snapshot, so a kind added by a later schema stage is
+    /// counted without this file changing (`LocalDataRecordReadTests.everyOtherKindCounts` enumerates
+    /// the same list). A count capped at one row per kind, stopping at the first kind that has one:
+    /// at a launch that is not a first launch this answers on its first non-empty kind, which keeps
+    /// the read inside spec §6's 20 ms budget on a store holding data.
+    public func holdsAnyRecord() async throws -> Bool {
+        let context = ModelContext(container)
+        for type in Self.currentModels where type != StoredLiveSnapshot.self {
+            if try Self.holdsARow(of: type, in: context) { return true }
+        }
+        return false
+    }
+
+    private static func holdsARow<T: PersistentModel>(of type: T.Type, in context: ModelContext) throws -> Bool {
+        var descriptor = FetchDescriptor<T>()
+        descriptor.fetchLimit = 1
+        return try context.fetchCount(descriptor) > 0
+    }
+
     public func removeAllLocalData() async throws {
         let context = ModelContext(container)
         // Never saved behind our back: the one save below is the only write.
```

The coordinator, still the only path to the store, throws rather than answers `false` when the store
fell back to memory. The in-memory fallback is empty by construction, so reading it would make every
such launch a first launch.

```diff
diff --git a/App/FocusBar/Session/SessionPersistenceCoordinator.swift b/App/FocusBar/Session/SessionPersistenceCoordinator.swift
index 519bf79..e932ec0 100644
--- a/App/FocusBar/Session/SessionPersistenceCoordinator.swift
+++ b/App/FocusBar/Session/SessionPersistenceCoordinator.swift
@@ -1715,6 +1715,21 @@ final class SessionPersistenceCoordinator {
         return try await localDataResetter.localDataCounts()
     }
 
+    /// Whether the store holds any record other than the live snapshot — the stored half of the
+    /// first-launch decision (first-run-onboarding ADR-0001, spec AC-06). The one path to that read,
+    /// like every other store access.
+    ///
+    /// Throws, rather than answering `false`, when stored data cannot be reached this launch: the
+    /// in-memory fallback is empty by construction, so reading it would call every such launch a
+    /// first launch and show the welcome each time (spec AC-06, the unreachable-store bullet). The
+    /// port is not even asked then (`FirstLaunchRecordReadTests.notDurableThrows`). Throws too with
+    /// no reset port, for `localDataCounts()`'s reason.
+    func holdsAnyRecord() async throws -> Bool {
+        guard isStoreDurable else { throw StoredDataNotReachable() }
+        guard let localDataResetter else { throw LocalDataResetUnavailable() }
+        return try await localDataResetter.holdsAnyRecord()
+    }
+
     /// Where the coordinator stands in a reset. `.holding` from `beginLocalDataReset()` until
     /// `endLocalDataReset` decides; `.replaying` while a failed reset's held writes are written back,
     /// so a write arriving during the replay queues behind them instead of overtaking an older one
@@ -2031,6 +2046,10 @@ final class SessionPersistenceCoordinator {
 /// silent zero or a silent success (app-chrome-settings ADR-0002).
 struct LocalDataResetUnavailable: Error, Equatable {}
 
+/// Thrown by `holdsAnyRecord()` in a launch whose store fell back to memory (CONTEXT, "Stored data not
+/// reachable this launch") — so the first-launch decision can tell "could not tell" from "nothing".
+struct StoredDataNotReachable: Error, Equatable {}
+
 /// Carries an error out of the write chain's non-throwing `Task` back to the caller that owned it.
 /// `@MainActor` throughout, so a plain reference type is sufficient.
 @MainActor
```

### 5.3 The preferences half — the record, and a presence check

The welcome record joins `FocusBarPreferenceKeys.all`, so a reset clears it.
`engineerPreferenceKeys` is derived from `all`, so a preference added later counts unless it is
named as bookkeeping. `holdsAnyEngineerPreference` checks presence, not value, because spec AC-06
counts a value saved back to its default.

```diff
diff --git a/App/FocusBar/AppChrome/AppChromePreferences.swift b/App/FocusBar/AppChrome/AppChromePreferences.swift
index 3b3e0e6..06d900b 100644
--- a/App/FocusBar/AppChrome/AppChromePreferences.swift
+++ b/App/FocusBar/AppChrome/AppChromePreferences.swift
@@ -33,11 +33,24 @@ enum FocusBarPreferenceKeys {
     static let notePromptBoundarySessionID = "session-flow.notePromptBoundarySessionID"
     /// The global shortcuts switch (global-hotkeys ADR-0005). Absent means on.
     static let globalShortcutsEnabled = "global-hotkeys.enabled"
+    /// The welcome record (first-run-onboarding ADR-0002): written when the welcome ends by Start,
+    /// Skip or closing. Listed below so a reset clears it and the welcome comes back (spec AC-10).
+    static let welcomeFinished = "first-run-onboarding.welcomeFinished"
 
     static let all: [String] = [
         showsDockIcon, menuBarTitleFormat, notePromptBoundaryEstablished, notePromptBoundarySessionID,
-        globalShortcutsEnabled,
+        globalShortcutsEnabled, welcomeFinished,
     ]
+
+    /// The keys that hold a choice the Engineer made — every key above except FocusBar's own
+    /// bookkeeping: the note-prompt boundary, which the launch establishes on its own, and the
+    /// welcome record, which the welcome writes. Their presence, whatever the value, means the
+    /// Engineer has used FocusBar before (first-run-onboarding ADR-0001, spec AC-06). Derived from
+    /// `all`, so a preference added there counts here unless it is named as bookkeeping
+    /// (`FirstLaunchDecisionTests.everyKeyIsClassified`).
+    static let engineerPreferenceKeys: [String] = all.filter {
+        ![notePromptBoundaryEstablished, notePromptBoundarySessionID, welcomeFinished].contains($0)
+    }
 }
 
 /// The Dock and menu-bar format choices (ADR-0001). Kept in the preferences domain, not the store,
@@ -54,6 +67,14 @@ protocol AppChromePreferenceStoring: AnyObject {
     /// the same reasons as the two above: it is read at launch whether or not the store opens, so a
     /// launch with an unreachable history neither blocks nor loses it (spec AC-12).
     var globalShortcutsEnabled: Bool { get set }
+    /// The welcome record (first-run-onboarding ADR-0002). Here, not in the store, so it does not
+    /// depend on the store opening: a welcome ended in a launch whose rhythm could not be saved is
+    /// still recorded (spec AC-07). Absent reads as `false`.
+    var welcomeFinished: Bool { get set }
+    /// Whether any key of `FocusBarPreferenceKeys.engineerPreferenceKeys` is present, whatever its
+    /// value — a presence check, because the getters above cannot tell "absent" from "saved at the
+    /// default", and spec AC-06 counts a value saved back to its default (ADR-0001).
+    var holdsAnyEngineerPreference: Bool { get }
     /// Removes every key in `FocusBarPreferenceKeys.all` — the reset's preferences step
     /// (ADR-0003). Afterwards every reader sees its first-launch default.
     func clearFocusBarPreferences()
@@ -90,6 +111,15 @@ final class UserDefaultsAppChromePreferences: AppChromePreferenceStoring {
         set { defaults.set(newValue, forKey: FocusBarPreferenceKeys.globalShortcutsEnabled) }
     }
 
+    var welcomeFinished: Bool {
+        get { defaults.bool(forKey: FocusBarPreferenceKeys.welcomeFinished) }
+        set { defaults.set(newValue, forKey: FocusBarPreferenceKeys.welcomeFinished) }
+    }
+
+    var holdsAnyEngineerPreference: Bool {
+        FocusBarPreferenceKeys.engineerPreferenceKeys.contains { defaults.object(forKey: $0) != nil }
+    }
+
     func clearFocusBarPreferences() {
         for key in FocusBarPreferenceKeys.all {
             defaults.removeObject(forKey: key)
```

### 5.4 The presenter — when it shows, the record, the settings window

`App/FocusBar/Onboarding/WelcomePresenter.swift`, in full. `gatherFacts()` asks the rule itself
whether the cheap facts leave the decision open ("would it show if nothing were stored"), so the
rule stays in one place. `end(_:)` writes the record on every ending and on none else.

```swift
// App/FocusBar/Onboarding/WelcomePresenter.swift
import Foundation
import FocusCore

/// What the presenter needs of a welcome window — `WelcomeWindowController` in the app, a recording
/// double in tests, so no test orders a window front (SAD §8, "Testing seams").
@MainActor
protocol WelcomeWindowing: AnyObject {
    var isOpen: Bool { get }
    func show()
    func bringToFront()
    func close()
}

extension WelcomeWindowController: WelcomeWindowing {}

/// The one owner of when the welcome shows, which window comes forward while it is open, and the
/// welcome record (first-run-onboarding ADR-0004).
///
/// - At launch, once the restore has returned, it gathers the facts of ADR-0001 and shows the
///   welcome only on a first launch (spec AC-06).
/// - After a successful reset, once its outcome message is dismissed, it shows a fresh welcome over
///   the defaults now in effect (spec AC-10).
/// - While the welcome is open, activations reach it through `bringToFront()` (spec AC-08).
/// - It writes the welcome record on every ending — Start, Skip, Escape, closing — and on none
///   else, so a quit with the welcome open records nothing (spec AC-03, AC-06).
@MainActor
final class WelcomePresenter {
    struct Dependencies {
        let preferences: any AppChromePreferenceStoring
        /// `SessionPersistenceCoordinator.canReachStoredData`.
        let storeIsDurable: () -> Bool
        /// `SessionPersistenceCoordinator.holdsAnyRecord()` — the one store read, off the main
        /// thread on the store's actor.
        let holdsAnyRecord: () async throws -> Bool
        /// Whether the restore left the timer idle is read from here.
        let session: SessionController
        /// A welcome over the owners as they are now — called at each showing, so a welcome shown
        /// after a reset snapshots the defaults, not what the last one saw.
        let makeModel: () -> WelcomeModel
        let makeWindow: (WelcomeModel) -> any WelcomeWindowing
        /// `SettingsWindowController.show()`, for a choice that did not take effect (spec §1).
        let showSettings: () -> Void
        /// Puts macOS's refusal back on the settings window's open-at-login row once it is open —
        /// its showing re-reads the login item, which clears the message.
        let presentLoginMessage: (String) -> Void
    }

    private let dependencies: Dependencies
    private var model: WelcomeModel?
    private var window: (any WelcomeWindowing)?

    init(dependencies: Dependencies) {
        self.dependencies = dependencies
    }

    var isOpen: Bool { window?.isOpen == true }

    /// Gathers the first-launch facts (ADR-0001) and shows the welcome if they say so. Returns
    /// whether it showed. Called once, after the launch restore has returned.
    @discardableResult
    func offerAtLaunch() async -> Bool {
        let facts = await gatherFacts()
        guard FirstLaunchDecision.showsWelcome(facts) else { return false }
        show()
        return true
    }

    /// The facts, cheap ones first: the restored state and the two preferences are read without
    /// waiting, and the store only when they leave the decision open (SAD §6, "A launch that is not a
    /// first launch") — so a launch after the welcome was finished reads nothing from the store
    /// (review 2026-12-20, F4). Whether they leave it open is asked of the rule itself, as "would it
    /// show if the store held nothing", so the rule stays in `FirstLaunchDecision` alone. A store
    /// that is not durable is not read at all: its in-memory fallback is empty by construction
    /// (spec AC-06, the unreachable-store bullet); a read that throws counts the same way.
    func gatherFacts() async -> FirstLaunchFacts {
        let preferences = dependencies.preferences
        var facts = FirstLaunchFacts(
            storedData: .notRead,
            restoredTimerIsIdle: dependencies.session.state == .idle,
            holdsAnyEngineerPreference: preferences.holdsAnyEngineerPreference,
            welcomeFinished: preferences.welcomeFinished
        )
        var ifNothingStored = facts
        ifNothingStored.storedData = .holdsNoRecord
        guard FirstLaunchDecision.showsWelcome(ifNothingStored) else { return facts }
        facts.storedData = .unreachable
        if dependencies.storeIsDurable(), let holds = try? await dependencies.holdsAnyRecord() {
            facts.storedData = holds ? .holdsARecord : .holdsNoRecord
        }
        return facts
    }

    /// A successful reset's outcome message has been dismissed: show a fresh welcome (spec AC-10).
    /// A welcome still open from before the reset is replaced without recording anything — its
    /// snapshot is of data that no longer exists, and the reset has just cleared the record anyway.
    func showAfterReset() {
        if let window {
            model?.onEnd = nil
            window.close()
            self.window = nil
            model = nil
        }
        show()
    }

    /// Brings an open welcome to the front (spec AC-08). Nothing when it is closed.
    func bringToFront() {
        window?.bringToFront()
    }

    // MARK: Private

    private func show() {
        let model = dependencies.makeModel()
        let window = dependencies.makeWindow(model)
        model.onEnd = { [weak self] ending in self?.end(ending) }
        self.model = model
        self.window = window
        window.show()
        Task { await model.loadNotificationState() }
    }

    /// Every ending records the welcome finished — in the preferences domain, so it is kept even when
    /// the rhythm could not be saved (spec AC-07) — and closes the window. A choice that did not take
    /// effect opens the settings window, which shows each state with its message (spec §1).
    private func end(_ ending: WelcomeEnding) {
        dependencies.preferences.welcomeFinished = true
        window?.close()
        window = nil
        model = nil
        guard case .started(let outcome) = ending, !outcome.everythingTookEffect else { return }
        dependencies.showSettings()
        if let message = outcome.loginMessage { dependencies.presentLoginMessage(message) }
    }
}
```

### 5.5 The model — the snapshot, the changed choices, the notifications row

`App/FocusBar/Onboarding/WelcomeModel.swift`, in full. `start()` compares each choice with
`opening`, not with what is in effect now (spec AC-12). `applyOpenAtLogin` also compares with what
macOS reports at Start (AC-05). The notifications row's tickets are review findings N1 and N3, and
the in-flight guard is N4.

```swift
// App/FocusBar/Onboarding/WelcomeModel.swift
import Foundation
import Observation
import FocusCore

/// The four choices the welcome offers (first-run-onboarding spec AC-01). One value, so the opening
/// snapshot and the values at Start compare choice by choice (ADR-0003).
struct WelcomeChoices: Equatable, Sendable {
    /// The preset the rhythm matches — `nil` when it matches none (a custom rhythm), which a first
    /// launch never has but a welcome opened on other data could.
    var preset: RhythmPreset?
    var showsDockIcon: Bool
    /// On, or waiting for approval — which counts as on, since the Engineer has asked for it
    /// (spec AC-01; app-chrome-settings CONTEXT, "Approval needed").
    var opensAtLogin: Bool
    var usesGlobalShortcuts: Bool
}

/// What did not take effect after Start (spec AC-05, AC-07). Empty when everything did.
struct WelcomeStartOutcome: Equatable, Sendable {
    /// The rhythm could not be saved: the preset runs for this launch only, and the coordinator's
    /// `.settingsWriteFailure` notice says so in the settings window (spec AC-07).
    var rhythmNotSaved = false
    /// Open at login is not as chosen — macOS refused, or waits for approval (spec AC-05).
    var openAtLoginNotInEffect = false
    /// macOS's refusal, in `AppChromeSettingsModel`'s words, for the settings window to show again
    /// once it is open (its `onWillShow` re-reads the login item, which clears the message).
    var loginMessage: String?

    var everythingTookEffect: Bool { !rhythmNotSaved && !openAtLoginNotInEffect }
}

/// How the welcome ended (spec AC-02, AC-03). The presenter writes the welcome record for both.
enum WelcomeEnding: Equatable, Sendable {
    case started(WelcomeStartOutcome)
    /// Skip, Escape or closing the window: nothing applied.
    case skipped
}

/// What the welcome's notifications row asks (ADR-0005) — `NotificationManager` in the app, a fake
/// in tests. A protocol so the row's tests need no notification centre.
@MainActor
protocol WelcomeNotificationAsking: AnyObject {
    func permissionState() async -> NotificationPermissionState
    func requestPermissionFromWelcome() async -> NotificationPermissionState
}

extension NotificationManager: WelcomeNotificationAsking {}

/// The owners the settings window already drives (ADR-0003). The welcome applies through them, so
/// each of its choices is "the same setting the settings window shows" by construction rather than
/// by a second copy kept in step.
@MainActor
struct WelcomeOwners {
    /// The rhythm in effect (`lastAppliedSettings`) and, for the session line, the timer state.
    let session: SessionController
    /// The settings window's form over its `SettingsController`: a changed preset is selected here
    /// too, so unsaved rhythm edits in an open window give way to it (spec AC-12).
    let settingsForm: SettingsFormModel
    /// `AppComposition.settingsCommit`: the write through the coordinator — the only path to the
    /// store — then the rhythm on the engine, under next-segment application.
    let commitRhythm: (AppSettings) async -> Bool
    let appChrome: AppChromeSettingsModel
    let shortcuts: GlobalShortcutsSettingsModel
    let notifications: any WelcomeNotificationAsking
}

/// The welcome's model (first-run-onboarding ADR-0003): a snapshot of what is in effect when it
/// opens, the Engineer's choices, and one ending — Start applies exactly the choices whose value
/// differs from the snapshot; Skip applies nothing.
///
/// The snapshot is taken once and never follows a change made in the settings window while the
/// welcome is open (spec AC-12), so a choice the Engineer did not touch here is never written back
/// over one they made there.
@MainActor
@Observable
final class WelcomeModel {
    /// What was in effect when the welcome opened.
    let opening: WelcomeChoices
    /// What macOS reported for open at login when the welcome opened, so the row can name approval
    /// needed as such. Not re-read while the welcome is open (spec AC-05).
    let openingLoginState: LoginItemState
    /// The Engineer's choices so far — the view binds to these.
    var choices: WelcomeChoices
    /// macOS's answer for notifications, `nil` until `loadNotificationState()` has read it.
    private(set) var notificationState: NotificationPermissionState?

    /// Called once, with how the welcome ended. Set by the presenter.
    @ObservationIgnored var onEnd: ((WelcomeEnding) -> Void)?

    @ObservationIgnored private let owners: WelcomeOwners
    /// The notifications row's write order. The row has two writers that each assign after an
    /// `await` — a re-read when the window becomes key and the button's request — so a read begun
    /// before the Engineer answered macOS could land after the answer and bring the button back
    /// (review 2026-12-20, N1), and of two overlapping reads the older could land last (N3). Each
    /// read takes a ticket when it starts and the answer one when it arrives; a write whose ticket is
    /// not newer than the last written is dropped, so the newest information wins whatever order the
    /// `await`s return in.
    @ObservationIgnored private var notificationTickets = 0
    @ObservationIgnored private var writtenNotificationTicket = 0
    /// Set while the button's request waits for macOS's answer (`allowNotifications()`).
    @ObservationIgnored private var isRequestingNotifications = false
    /// Set by the first ending; a later Start or Skip — the window closing after Start, a second
    /// Return — does nothing, so the welcome applies and reports at most once.
    @ObservationIgnored private var hasEnded = false

    init(owners: WelcomeOwners) {
        self.owners = owners
        // Read from macOS now: the settings window's last reading may be from before.
        owners.appChrome.refreshLoginItem()
        openingLoginState = owners.appChrome.loginItemState
        let snapshot = WelcomeChoices(
            preset: Self.preset(matching: Self.rhythmInEffect(owners.session)),
            showsDockIcon: owners.appChrome.dockIconVisible,
            opensAtLogin: openingLoginState != .off,
            usesGlobalShortcuts: owners.shortcuts.isOn
        )
        opening = snapshot
        choices = snapshot
    }

    /// Whether the line "a new preset applies from the next segment" shows next to the presets
    /// (spec AC-09). Reads the controller's observable state, so a view showing it follows the timer.
    var showsNextSegmentLine: Bool { Self.showsNextSegmentLine(for: owners.session.state) }

    /// A session in progress — a focus, overtime, a break or a paused segment — and not resting
    /// between segments or idle, where a new preset applies to the very next start anyway.
    static func showsNextSegmentLine(for state: TimerState) -> Bool {
        switch state {
        case .focus, .overtime, .breakRunning, .paused: return true
        case .idle, .awaitingNext: return false
        }
    }

    /// Both shortcuts as the settings section lists them — action, combination in the current
    /// layout, and why one is unavailable (spec AC-11, global-hotkeys AC-07). With the welcome's
    /// switch turned off no row gives a reason: turning it off is what Start would apply, and a
    /// combination FocusBar is about to release is not "unavailable".
    var shortcutRows: [GlobalShortcutsSettingsModel.Row] {
        let rows = owners.shortcuts.rows
        guard !choices.usesGlobalShortcuts else { return rows }
        return rows.map { .init(shortcut: $0.shortcut, action: $0.action, combination: $0.combination, status: nil) }
    }

    /// The row offers its button only while macOS has not been asked (spec AC-04).
    var offersNotificationButton: Bool { notificationState == .notAsked }

    /// Reads macOS's answer for the row. Never asks. Numbered when it starts, so it lands only if
    /// nothing newer — a read started after it, or the button's answer — has landed first
    /// (`writeNotificationState`).
    func loadNotificationState() async {
        let ticket = takeNotificationTicket()
        let state = await owners.notifications.permissionState()
        writeNotificationState(state, ticket: ticket)
    }

    /// The row's button: asks macOS through the launch's one-shot (ADR-0005), then shows its answer.
    /// Does nothing once macOS has an answer, so FocusBar never asks again by itself, nor while its
    /// own request is waiting for the Engineer — a second press would find the one-shot spent and
    /// could land "not asked" just after the answer (review 2026-12-20, round 4). The answer is
    /// numbered when it arrives, so it is newer than every read begun before the Engineer answered.
    func allowNotifications() async {
        guard notificationState == .notAsked, !isRequestingNotifications else { return }
        isRequestingNotifications = true
        defer { isRequestingNotifications = false }
        let answer = await owners.notifications.requestPermissionFromWelcome()
        writeNotificationState(answer, ticket: takeNotificationTicket())
    }

    private func takeNotificationTicket() -> Int {
        notificationTickets += 1
        return notificationTickets
    }

    /// Writes the row only if `ticket` is newer than the last one written.
    private func writeNotificationState(_ state: NotificationPermissionState, ticket: Int) {
        guard ticket > writtenNotificationTicket else { return }
        writtenNotificationTicket = ticket
        notificationState = state
    }

    /// Applies each changed choice, then ends the welcome as started with what did not take effect.
    ///
    /// The synchronous choices go first, so the Dock icon and the shortcuts are in effect before the
    /// rhythm's write is awaited (spec §6, "Start applied").
    func start() async {
        guard !hasEnded else { return }
        hasEnded = true
        let chosen = choices
        var outcome = WelcomeStartOutcome()
        if chosen.showsDockIcon != opening.showsDockIcon {
            owners.appChrome.setDockIconVisible(chosen.showsDockIcon)
        }
        if chosen.usesGlobalShortcuts != opening.usesGlobalShortcuts {
            owners.shortcuts.setOn(chosen.usesGlobalShortcuts)
        }
        if chosen.opensAtLogin != opening.opensAtLogin {
            applyOpenAtLogin(chosen.opensAtLogin, to: &outcome)
        }
        if chosen.preset != opening.preset, let preset = chosen.preset {
            outcome.rhythmNotSaved = !(await commit(preset))
        }
        onEnd?(.started(outcome))
    }

    /// Skip, Escape or closing the window: nothing is applied and macOS is asked nothing.
    func skip() {
        guard !hasEnded else { return }
        hasEnded = true
        onEnd?(.skipped)
    }

    // MARK: Private

    /// Asks macOS only when the switch differs from the state it reports now, as well as from the
    /// opening one — so a change made in System Settings while the welcome was open is never undone
    /// (spec AC-05). Not in effect unless macOS then reports exactly the chosen state: waiting for
    /// approval counts as on for the switch, but is not yet the on the Engineer chose, so the
    /// settings window opens to say where to allow it.
    private func applyOpenAtLogin(_ on: Bool, to outcome: inout WelcomeStartOutcome) {
        owners.appChrome.refreshLoginItem()
        if on != (owners.appChrome.loginItemState != .off) {
            owners.appChrome.setOpenAtLogin(on)
            outcome.loginMessage = owners.appChrome.loginItemMessage
        }
        outcome.openAtLoginNotInEffect = owners.appChrome.loginItemState != (on ? .on : .off)
    }

    /// The preset's four numbers over the behaviour toggles in effect (spec AC-02). Selected in the
    /// settings form first, so an open settings window shows the preset and its later save keeps it
    /// instead of writing unsaved edits back over it (spec AC-12); its other staged edits stay.
    private func commit(_ preset: RhythmPreset) async -> Bool {
        let base = Self.rhythmInEffect(owners.session)
        owners.settingsForm.selectPreset(preset)
        return await owners.commitRhythm(AppSettings(
            focusDuration: preset.focusDuration,
            shortBreakDuration: preset.shortBreakDuration,
            longBreakDuration: preset.longBreakDuration,
            focusesBeforeLongBreak: preset.focusesBeforeLongBreak,
            overtimeEnabled: base.overtimeEnabled,
            autoStartEnabled: base.autoStartEnabled
        ))
    }

    /// The rhythm the engine runs on — Deep Work's defaults before any was committed, as
    /// `SessionController.start` assumes.
    private static func rhythmInEffect(_ session: SessionController) -> AppSettings {
        session.lastAppliedSettings ?? .mvpDefaults(focusDuration: RhythmPreset.deepWork.focusDuration)
    }

    private static func preset(matching settings: AppSettings) -> RhythmPreset? {
        let rhythm = ActiveRhythm(
            focusDuration: settings.focusDuration, shortBreakDuration: settings.shortBreakDuration,
            longBreakDuration: settings.longBreakDuration, focusesBeforeLongBreak: settings.focusesBeforeLongBreak)
        if case .preset(let preset) = rhythm { return preset }
        return nil
    }
}
```

### 5.6 The notifications row's source — the one-shot request, read fresh

`NotificationManager` gains the row's state and the button's request. The request goes through
`requestPermissionIfNeeded()`, the one-shot a focus start spends (ADR-0005).

```diff
diff --git a/App/FocusBar/Notifications/NotificationManager.swift b/App/FocusBar/Notifications/NotificationManager.swift
index 7a49fde..64bcebe 100644
--- a/App/FocusBar/Notifications/NotificationManager.swift
+++ b/App/FocusBar/Notifications/NotificationManager.swift
@@ -35,6 +35,28 @@ extension UNUserNotificationCenter: UserNotificationCentering {
     }
 }
 
+/// What macOS allows for FocusBar's notifications, as the welcome shows it (first-run-onboarding
+/// AC-04). FocusBar has no notifications setting of its own; this is only ever a fresh reading.
+enum NotificationPermissionState: Equatable, Sendable {
+    /// macOS has not been asked yet: the welcome offers its button.
+    case notAsked
+    /// Allowed — provisional delivery included, which shows notifications quietly.
+    case allowed
+    /// Declined in macOS's prompt or turned off in System Settings, where it can be turned back on.
+    case denied
+
+    /// Any status a later macOS adds reads as denied: the row then says where to turn notifications
+    /// on, which is never wrong, rather than claiming they are on.
+    init(status: UNAuthorizationStatus) {
+        switch status {
+        case .notDetermined: self = .notAsked
+        case .authorized, .provisional: self = .allowed
+        case .denied: self = .denied
+        @unknown default: self = .denied
+        }
+    }
+}
+
 /// What `NotificationManager` needs to know about the coordinator's fan-out, and nothing more — a
 /// read-only seam, so the notifier holds no path to the store (review round 11, R11-F5).
 @MainActor
@@ -182,6 +204,22 @@ final class NotificationManager: NSObject {
         _ = try? await center.requestAuthorization(options: [.alert])
     }
 
+    /// What the welcome's notifications row shows (first-run-onboarding AC-04, ADR-0005): macOS's
+    /// answer, read fresh like every other read of it here (AC-10). Never asks.
+    func permissionState() async -> NotificationPermissionState {
+        NotificationPermissionState(status: await center.currentAuthorizationStatus())
+    }
+
+    /// The welcome's "Allow notifications" button (first-run-onboarding AC-04, ADR-0005): asks
+    /// through `requestPermissionIfNeeded()`, the same one-shot a focus start spends, then answers
+    /// with what macOS reports. So a launch asks at most once, whichever comes first — the button or
+    /// a focus started from the popover — and choosing the button again asks nothing
+    /// (`NotificationManagerWelcomeTests.welcomeRequestSpendsTheOneShot`).
+    func requestPermissionFromWelcome() async -> NotificationPermissionState {
+        await requestPermissionIfNeeded()
+        return await permissionState()
+    }
+
     /// The coordinator's secondary-observer closure shape (T7). Invalidates the staleness token
     /// FIRST (AC-09: a tap that arrives after ANY later transition — a manual start/cancel just as
     /// much as a new completion — must be a no-op) — *unless a newer `observe` has already
```

### 5.7 The window — Return, Escape, closing, and key state

`App/FocusBar/Onboarding/WelcomeWindowController.swift`, in full. The `isKeyForKeys` guard in
`performKeyEquivalent` is the review's one major finding, F1. Before it, a Return committing a
minutes field in a key settings window could start the welcome. `windowDidBecomeKey` is F3.

```swift
// App/FocusBar/Onboarding/WelcomeWindowController.swift
import AppKit
import SwiftUI

/// The welcome's window (first-run-onboarding SAD §5): the page at its own size, Return and Escape,
/// closing as Skip, shown with activation and brought forward on request.
///
/// It is the one window FocusBar opens on its own (spec §1, narrowing app-chrome-settings AC-06b);
/// `WelcomePresenter` decides when. The activation is injectable, as in `SettingsWindowController`,
/// so no test activates the test host.
@MainActor
final class WelcomeWindowController: NSObject, NSWindowDelegate {
    private(set) var window: WelcomeWindow?
    let model: WelcomeModel

    /// Brings FocusBar in front of other apps — an agent app's window otherwise opens behind the
    /// app the Engineer was in (spec AC-01, AC-08).
    var activateApp: () -> Void = { NSApp.activate(ignoringOtherApps: true) }

    /// Set while the window's own close button is closing it, so the presenter's `close()` — called
    /// from inside that same close, through the model's ending — does not close it a second time.
    private var isClosingFromWindow = false

    init(model: WelcomeModel) {
        self.model = model
        super.init()
    }

    /// Whether the welcome is on screen — what the activation rule's `welcomeIsOpen` reads.
    var isOpen: Bool { window?.isVisible == true }

    /// Shows the welcome in front of other apps, with the keyboard focus in it (spec AC-01). The
    /// window is built once and reused.
    func show() {
        if let window {
            window.makeKeyAndOrderFront(nil)
            activateApp()
            return
        }
        let hosting = NSHostingController(rootView: WelcomeWindowLayout.sized(AnyView(WelcomeView(model: model))))
        let newWindow = WelcomeWindow(contentViewController: hosting)
        newWindow.title = WelcomeView.title
        newWindow.styleMask = [.titled, .closable]
        newWindow.delegate = self
        newWindow.isReleasedWhenClosed = false
        newWindow.onReturn = { [weak model] in Task { await model?.start() } }
        newWindow.onEscape = { [weak model] in model?.skip() }
        newWindow.center()
        window = newWindow
        newWindow.makeKeyAndOrderFront(nil)
        activateApp()
    }

    /// Brings an open welcome back in front, its choices as they were (spec AC-08). Nothing before
    /// it is shown.
    func bringToFront() {
        guard let window, window.isVisible else { return }
        window.makeKeyAndOrderFront(nil)
        activateApp()
    }

    /// Closes the window once the welcome has ended. Ends nothing itself.
    func close() {
        guard !isClosingFromWindow else { return }
        window?.close()
    }

    /// Coming back to the welcome re-reads the notifications row: a focus started from the popover
    /// while the welcome is open spends the one-shot request and macOS asks (spec AC-04), so the row
    /// read at opening would still offer a button that can no longer ask (review 2026-12-20, F3).
    /// Never asks; only reads.
    func windowDidBecomeKey(_ notification: Notification) {
        Task { [model] in await model.loadNotificationState() }
    }

    /// The close button, or the close command: Skip (spec AC-03).
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        isClosingFromWindow = true
        defer { isClosingFromWindow = false }
        model.skip()
        return true
    }
}

/// The welcome's window: Return starts and Escape skips, whatever control has the focus — the page
/// has no text field to claim either key. The SwiftUI buttons also carry `.keyboardShortcut`, for
/// the default button's look; whichever handler a key press reaches first, the model ends once.
final class WelcomeWindow: NSWindow {
    var onReturn: (() -> Void)?
    var onEscape: (() -> Void)?
    /// Whether the window is key — `isKeyWindow`, injectable because the test host may or may not
    /// make a window key, depending on whether its app happens to be active, so a test sets each
    /// answer rather than relying on the host's.
    var isKeyForKeys: (NSWindow) -> Bool = { $0.isKeyWindow }

    /// Return or the keypad's Enter, with no modifier — only while this window is key. AppKit can
    /// offer a key equivalent to windows other than the key one, and the settings window may be
    /// key with the welcome open (spec AC-12): a Return committing a minutes field there must not
    /// start the welcome, nor — through the hosted page's `.keyboardShortcut`s, which `super`
    /// would reach — an Escape skip it (review 2026-12-20, F1). Not key: nothing here handles it.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard isKeyForKeys(self) else { return false }
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if event.type == .keyDown, modifiers.isEmpty, Self.returnKeyCodes.contains(event.keyCode) {
            onReturn?()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    /// Escape reaches here through the responder chain when nothing in the page handles it.
    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }

    /// Return and the keypad's Enter.
    static let returnKeyCodes: Set<UInt16> = [0x24, 0x4C]
}
```

### 5.8 The user-facing surface — the page and its copy

`App/FocusBar/Onboarding/WelcomeView.swift`, in full. The switches reuse the settings window's own
labels. The page is pinned to a width and sized to its own height, the rule the settings window
learned from the real app.

```swift
// App/FocusBar/Onboarding/WelcomeView.swift
import SwiftUI
import FocusCore

/// The welcome's width and its sizing rule, shared by the view's tests and
/// `WelcomeWindowController`. A window gives hosted SwiftUI content the smallest size it accepts,
/// and a `Text` accepts almost none, so the page is pinned to a width and sized to its own height —
/// the rule `SettingsWindowController.sized` learned from the real app.
enum WelcomeWindowLayout {
    static let contentWidth: CGFloat = 440

    static func sized(_ content: AnyView) -> AnyView {
        AnyView(
            content
                .frame(width: contentWidth, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        )
    }
}

/// The welcome's one page (first-run-onboarding spec AC-01): where FocusBar lives and how to reach
/// it, the preset, the Dock icon, open at login, the global shortcuts, the notifications row, and
/// Start / Skip. Every action goes through `WelcomeModel`, where it is tested — a hosted control is
/// not something a test can click on this host (`HostedToggleBridging`).
///
/// The switches reuse the settings window's own labels, so a control reads the same in both places.
struct WelcomeView: View {
    @Bindable var model: WelcomeModel

    static let title = "Welcome to FocusBar"
    static let whereText =
        "FocusBar lives in the menu bar at the top of your screen: look for the timer icon near the clock. "
            + "Click it to start a focus."
    static let ifHiddenText =
        "If you cannot see it — a crowded menu bar can hide it behind the camera notch — turn on the Dock icon "
            + "below, use the global shortcuts, or open FocusBar again from Finder, Launchpad or Spotlight, "
            + "which brings its window to the front."
    static let presetPickerLabel = "Rhythm"
    static let nextSegmentText = "A session is in progress: a new rhythm applies from the next segment."
    static let notificationsHeading = "Notifications"
    static let notificationsExplanation = "FocusBar tells you when a focus or a break ends."
    static let allowNotificationsLabel = "Allow Notifications…"
    static let startLabel = "Start"
    static let skipLabel = "Skip"

    /// The settings window's preset order.
    static let presetOrder: [RhythmPreset] = RhythmPreset.allCases

    /// "25 min focus, 5 min break".
    static func presetDetail(_ preset: RhythmPreset) -> String {
        "\(minutes(preset.focusDuration)) min focus, \(minutes(preset.shortBreakDuration)) min break"
    }

    static func notificationText(for state: NotificationPermissionState) -> String {
        switch state {
        case .notAsked: return "macOS has not asked yet."
        case .allowed: return "Notifications are on."
        case .denied: return "Notifications are off. Turn them on in System Settings › Notifications › FocusBar."
        }
    }

    /// Approval needed, named as the settings window names it (spec AC-01; app-chrome-settings AC-03).
    static func loginDetail(for model: WelcomeModel) -> String? {
        model.openingLoginState == .approvalNeeded ? AppChromeSectionView.approvalNeededText : nil
    }

    /// Every control's label, in reading order — each distinct, so VoiceOver announces each by what
    /// it does (spec §6, "Keyboard and VoiceOver").
    static let controlLabels: [String] = [
        presetPickerLabel, AppChromeSectionView.dockIconLabel, AppChromeSectionView.openAtLoginLabel,
        GlobalShortcutsSettingsModel.switchLabel, allowNotificationsLabel, skipLabel, startLabel,
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(Self.title)
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
            Text(Self.whereText)
                .fixedSize(horizontal: false, vertical: true)
            Text(Self.ifHiddenText)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Divider()

            Picker(Self.presetPickerLabel, selection: $model.choices.preset) {
                ForEach(Self.presetOrder, id: \.self) { preset in
                    Text("\(preset.displayName) — \(Self.presetDetail(preset))")
                        .tag(Optional(preset))
                }
            }
            .pickerStyle(.radioGroup)
            if model.showsNextSegmentLine {
                Text(Self.nextSegmentText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Toggle(AppChromeSectionView.dockIconLabel, isOn: $model.choices.showsDockIcon)

            VStack(alignment: .leading, spacing: 2) {
                Toggle(AppChromeSectionView.openAtLoginLabel, isOn: $model.choices.opensAtLogin)
                if let detail = Self.loginDetail(for: model) {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            VStack(alignment: .leading, spacing: 2) {
                Toggle(GlobalShortcutsSettingsModel.switchLabel, isOn: $model.choices.usesGlobalShortcuts)
                ForEach(model.shortcutRows) { row in
                    VStack(alignment: .leading, spacing: 1) {
                        HStack {
                            Text(row.action)
                            Spacer()
                            Text(row.combination)
                                .monospaced()
                                .foregroundStyle(model.choices.usesGlobalShortcuts ? .primary : .secondary)
                        }
                        if let status = row.status {
                            Text(status)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .font(.callout)
                    .padding(.leading, 20)
                    .accessibilityElement(children: .combine)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(Self.notificationsHeading)
                    .font(.subheadline)
                Text(Self.notificationsExplanation)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if model.offersNotificationButton {
                    Button(Self.allowNotificationsLabel) { Task { await model.allowNotifications() } }
                } else if let state = model.notificationState {
                    Text(Self.notificationText(for: state))
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            HStack {
                Spacer()
                Button(Self.skipLabel) { model.skip() }
                    .keyboardShortcut(.cancelAction)
                Button(Self.startLabel) { Task { await model.start() } }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
    }

    private static func minutes(_ duration: Duration) -> Int {
        Int(duration.components.seconds / 60)
    }
}
```

### 5.9 Activations while it is open

`ActivationFacts` gains `welcomeIsOpen`, defaulting to closed so the `app-chrome-settings` matrices
keep their meaning. `ActivationResponse.target` answers none, settings or welcome. With the welcome
closed it is the old settings rule exactly.

```diff
diff --git a/App/FocusBar/AppChrome/AppPresentation.swift b/App/FocusBar/AppChrome/AppPresentation.swift
index 64c8989..b49f1f6 100644
--- a/App/FocusBar/AppChrome/AppPresentation.swift
+++ b/App/FocusBar/AppChrome/AppPresentation.swift
@@ -80,15 +80,50 @@ struct ActivationFacts: Equatable, Sendable, CustomStringConvertible {
     /// switch-in once the launch wiring had finished, and opened the settings window (review
     /// 2026-12-19, finding 3). Decided by `AppComposition.isLaunchActivation`.
     var isLaunchActivation: Bool
+    /// The welcome is on screen (first-run-onboarding ADR-0004). While it is, every route that would
+    /// bring the settings window forward brings the welcome forward instead (spec AC-08). Defaults to
+    /// closed, so the app-chrome-settings matrices keep their meaning unchanged.
+    var welcomeIsOpen: Bool = false
 
     var description: String {
-        "\(presentation) visible:\(hasVisibleWindow) finished:\(launchFinished) menuBarClick:\(activationFromMenuBarClick) launch:\(isLaunchActivation)"
+        "\(presentation) visible:\(hasVisibleWindow) finished:\(launchFinished) menuBarClick:\(activationFromMenuBarClick) launch:\(isLaunchActivation) welcome:\(welcomeIsOpen)"
     }
 }
 
+/// Which FocusBar window an activation brings forward (first-run-onboarding ADR-0004).
+enum ActivationTarget: Equatable, Sendable {
+    case none
+    case settings
+    case welcome
+}
+
 /// The reopen / switch-in rule of ADR-0006, pure so every combination is a unit test.
 enum ActivationResponse {
 
+    /// Which window `event` brings forward (first-run-onboarding ADR-0004, spec AC-08).
+    ///
+    /// While the welcome is open it takes the settings window's place on every route that would have
+    /// brought that window forward — also when the settings window is open too, and whether or not a
+    /// window is visible, since the welcome itself is: a reopen in either presentation, and a
+    /// switch-in with the Dock icon that is neither FocusBar's own click on the menu-bar item or a
+    /// notification nor its own start. With the welcome closed this is `showsSettingsWindow` exactly
+    /// (`WelcomePresenterTests.closedWelcomeKeepsTheSettingsRule`).
+    static func target(for event: ActivationEvent, _ facts: ActivationFacts) -> ActivationTarget {
+        guard facts.launchFinished else { return .none }
+        if facts.welcomeIsOpen {
+            switch event {
+            case .reopen:
+                return .welcome
+            case .becameActive:
+                let isSwitchIn = facts.presentation == .regular
+                    && !facts.activationFromMenuBarClick
+                    && !facts.isLaunchActivation
+                return isSwitchIn ? .welcome : .none
+            }
+        }
+        return showsSettingsWindow(for: event, facts) ? .settings : .none
+    }
+
     /// Whether `event` brings the settings window forward.
     ///
     /// - A reopen always does once launch has finished, in either presentation: it is an explicit
```

### 5.10 A reset brings it back; a refusal is put back on the settings window

`LocalDataResetPrompt` takes a required `onResetDone`, called only for a reset that ran, after its
message returns. `presentLoginItemMessage` puts macOS's refusal back on the settings window's
open-at-login row: the window's showing re-reads the login item, which clears the message.

```diff
diff --git a/App/FocusBar/AppChrome/LocalDataResetPrompt.swift b/App/FocusBar/AppChrome/LocalDataResetPrompt.swift
index a387012..a6d5a9e 100644
--- a/App/FocusBar/AppChrome/LocalDataResetPrompt.swift
+++ b/App/FocusBar/AppChrome/LocalDataResetPrompt.swift
@@ -14,7 +14,9 @@ protocol ResetAlertPresenting: AnyObject {
 
 /// The settings window's "Reset local data…" action: asks `LocalDataReset`, shows the confirmation
 /// or the refusal, and after a confirmation shows the outcome (spec AC-09 to AC-16). It never
-/// decides anything itself; every rule lives in `LocalDataReset`.
+/// decides anything itself; every rule lives in `LocalDataReset`. Once a reset that ran has had its
+/// outcome dismissed it calls `onResetDone` (first-run-onboarding AC-10), which brings the welcome
+/// back.
 @MainActor
 @Observable
 final class LocalDataResetPrompt {
@@ -25,14 +27,22 @@ final class LocalDataResetPrompt {
 
     @ObservationIgnored private let reset: LocalDataReset
     @ObservationIgnored private let alerts: any ResetAlertPresenting
+    /// Called once per reset that ran — done, or done with open at login still on — after its
+    /// message returns, so the welcome is never put up under that message; never for a refusal, a
+    /// failure or a cancelled confirmation (`LocalDataResetPromptCallbackTests`). A required
+    /// parameter, so a composition that forgets to bring the welcome back does not compile; not
+    /// private, so a composition test can call what the wiring passed without showing the real
+    /// alerts (`WelcomeCompositionTests.resetCallbackBringsAFreshWelcome`).
+    @ObservationIgnored let onResetDone: @MainActor () -> Void
 
     static let notResetTitle = "Local data was not reset"
     static let resetTitle = "Local data was reset"
     static let doneMessage = "FocusBar is back to its first launch."
 
-    init(reset: LocalDataReset, alerts: any ResetAlertPresenting) {
+    init(reset: LocalDataReset, alerts: any ResetAlertPresenting, onResetDone: @escaping @MainActor () -> Void) {
         self.reset = reset
         self.alerts = alerts
+        self.onResetDone = onResetDone
     }
 
     func run() async {
@@ -58,8 +68,10 @@ final class LocalDataResetPrompt {
             await alerts.inform(title: Self.notResetTitle, message: LocalDataReset.failedMessage)
         case .done:
             await alerts.inform(title: Self.resetTitle, message: Self.doneMessage)
+            onResetDone()
         case .doneButOpenAtLoginStillOn:
             await alerts.inform(title: Self.resetTitle, message: LocalDataReset.openAtLoginStillOnMessage)
+            onResetDone()
         }
     }
 }
```

```diff
diff --git a/App/FocusBar/AppChrome/AppChromeSettingsModel.swift b/App/FocusBar/AppChrome/AppChromeSettingsModel.swift
index 00deda9..aa6e2ce 100644
--- a/App/FocusBar/AppChrome/AppChromeSettingsModel.swift
+++ b/App/FocusBar/AppChrome/AppChromeSettingsModel.swift
@@ -73,6 +73,14 @@ final class AppChromeSettingsModel {
         }
     }
 
+    /// Puts a refusal macOS gave elsewhere on the open-at-login row. The welcome's Start asks macOS
+    /// itself, then opens the settings window for a choice that did not take effect — whose showing
+    /// re-reads the login item and so drops the message (`refreshLoginItem()`); this puts the words
+    /// back once the window is open (first-run-onboarding AC-05).
+    func presentLoginItemMessage(_ message: String) {
+        loginItemMessage = message
+    }
+
     func openLoginItemsSettings() {
         loginItem.openLoginItemsSettings()
     }
```

### 5.11 What turns it on — the composition

`WelcomeDependencies` has no default, so production passes the real window and
`NotificationManager` from `applicationDidFinishLaunching` only, and no test can put a window in
front of the owner's apps or ask macOS for permission. The offer waits for the shortcut claim, which
itself waits for the restore. The feature needs no `project.yml` or `Makefile` change: the new files
sit under the existing source roots `App/FocusBar` and `App/FocusBarTests`, which XcodeGen enumerates
at generation time.

```diff
diff --git a/App/FocusBar/FocusBarApp.swift b/App/FocusBar/FocusBarApp.swift
index 5b3de1d..56cc92f 100644
--- a/App/FocusBar/FocusBarApp.swift
+++ b/App/FocusBar/FocusBarApp.swift
@@ -179,6 +179,11 @@ enum AppComposition {
         let globalShortcuts: GlobalShortcutController
         let globalShortcutsModel: GlobalShortcutsSettingsModel
         let globalShortcutsClaimed: Task<Void, Never>
+        /// first-run-onboarding T10: the welcome's one owner, and the launch's offer — which answers
+        /// whether the welcome was shown — exposed so a test can await the decision instead of
+        /// sleeping.
+        let welcomePresenter: WelcomePresenter
+        let welcomeOffered: Task<Bool, Never>
     }
 
     /// What the global shortcuts act on outside FocusBar (global-hotkeys ADR-0001): the system
@@ -210,6 +215,22 @@ enum AppComposition {
         let presentation: any PresentationApplying
     }
 
+    /// What the welcome acts on outside FocusBar's own state: its window, which orders itself front
+    /// and activates the app, and the notification permission it can ask for (first-run-onboarding
+    /// SAD §8, "Testing seams"). Required by `wirePersistence`, with no default: production passes
+    /// `system(notifications:)` from `applicationDidFinishLaunching` only, with the launch's own
+    /// `NotificationManager`; a test passes a recording window and a scripted permission, so no test
+    /// puts a window in front of the owner's apps or asks macOS for permission.
+    struct WelcomeDependencies {
+        let makeWindow: @MainActor (WelcomeModel) -> any WelcomeWindowing
+        let notifications: any WelcomeNotificationAsking
+
+        @MainActor
+        static func system(notifications: NotificationManager) -> Self {
+            Self(makeWindow: { WelcomeWindowController(model: $0) }, notifications: notifications)
+        }
+    }
+
     /// The production Today model (today-worklog T12): the system pasteboard, the autoupdating
     /// calendar (so a time-zone or calendar change is seen at the next read without a relaunch),
     /// and a continuous-clock sleeper for the wait until the day boundary. Separate from
@@ -291,6 +312,7 @@ enum AppComposition {
         todayModel: TodayModel,
         appChrome: AppChromeDependencies,
         globalShortcuts shortcutDependencies: GlobalShortcutDependencies,
+        welcome welcomeDependencies: WelcomeDependencies,
         notificationCenter: NotificationCenter = NSWorkspace.shared.notificationCenter,
         notificationAuthorizationCenter: any UserNotificationCentering = UNUserNotificationCenter.current(),
         /// Threaded into `SettingsWindowController`'s own `commitTimeout` (review round 8, R8-1) —
@@ -433,8 +455,13 @@ enum AppComposition {
                 globalShortcuts: globalShortcutsModel
             )
         )
+        // first-run-onboarding AC-10: a reset that ran brings the welcome back once its message is
+        // dismissed. The presenter needs the settings window, built below, so the prompt reaches it
+        // the way the alerts reach that window.
+        weak var welcomeSource: WelcomePresenter?
         let localDataResetPrompt = LocalDataResetPrompt(
-            reset: localDataReset, alerts: SystemResetAlerts(window: { alertWindowSource?.window })
+            reset: localDataReset, alerts: SystemResetAlerts(window: { alertWindowSource?.window }),
+            onResetDone: { welcomeSource?.showAfterReset() }
         )
         let appChromeSection = AppChromeSection(model: appChromeModel, resetPrompt: localDataResetPrompt)
 
@@ -504,6 +531,37 @@ enum AppComposition {
             globalShortcutsModel.apply()
         }
 
+        // first-run-onboarding T10 (ADR-0004): the welcome's one owner. Each showing builds its model
+        // over the owners as they are then, so a welcome after a reset snapshots the defaults.
+        // The settings window's own commit path: the write through the coordinator, then the rhythm
+        // on the engine unless a reset intervened (`settingsCommit`'s doc).
+        let welcomeRhythmCommit = settingsCommit(coordinator: coordinator, controller: controller)
+        let welcomePresenter = WelcomePresenter(dependencies: WelcomePresenter.Dependencies(
+            preferences: appChrome.preferences,
+            storeIsDurable: { [weak coordinator] in coordinator?.canReachStoredData ?? false },
+            holdsAnyRecord: { [weak coordinator] in
+                guard let coordinator else { throw StoredDataNotReachable() }
+                return try await coordinator.holdsAnyRecord()
+            },
+            session: controller,
+            makeModel: {
+                WelcomeModel(owners: WelcomeOwners(
+                    session: controller, settingsForm: settingsFormModel, commitRhythm: welcomeRhythmCommit,
+                    appChrome: appChromeModel, shortcuts: globalShortcutsModel,
+                    notifications: welcomeDependencies.notifications))
+            },
+            makeWindow: welcomeDependencies.makeWindow,
+            showSettings: { [weak settingsWindowController] in settingsWindowController?.show() },
+            presentLoginMessage: { appChromeModel.presentLoginItemMessage($0) }
+        ))
+        welcomeSource = welcomePresenter
+        // Spec AC-06: decided once the restore has returned — after the claim, which awaits it too,
+        // so the welcome's shortcut rows show whether each combination was claimed.
+        let welcomeOffered = Task { @MainActor in
+            await globalShortcutsClaimed.value
+            return await welcomePresenter.offerAtLaunch()
+        }
+
         return PersistenceWiring(
             coordinator: coordinator, lifecycleObserver: observer, restored: restored,
             settingsController: settingsController, settingsWindowController: settingsWindowController,
@@ -512,7 +570,8 @@ enum AppComposition {
             appChromeModel: appChromeModel, localDataReset: localDataReset,
             localDataResetPrompt: localDataResetPrompt,
             globalShortcuts: globalShortcuts, globalShortcutsModel: globalShortcutsModel,
-            globalShortcutsClaimed: globalShortcutsClaimed
+            globalShortcutsClaimed: globalShortcutsClaimed,
+            welcomePresenter: welcomePresenter, welcomeOffered: welcomeOffered
         )
     }
 
@@ -602,11 +661,24 @@ enum AppComposition {
         notifier.onResponse = { [weak menuBar] in menuBar?.markOwnActivation() }
     }
 
+    /// What `handleActivation`'s `bringWelcomeForward` is for this presenter: the presenter's
+    /// `bringToFront` while its welcome is open, `nil` otherwise — including before the launch wiring
+    /// has built it (first-run-onboarding ADR-0004).
+    @MainActor
+    static func welcomeForward(_ presenter: WelcomePresenter?) -> (@MainActor () -> Void)? {
+        guard let presenter, presenter.isOpen else { return nil }
+        return { presenter.bringToFront() }
+    }
+
+    /// - `bringWelcomeForward`: non-`nil` exactly while the welcome is open — the rule's
+    ///   `welcomeIsOpen` fact, as `showSettings`'s presence is its `launchFinished` (first-run-
+    ///   onboarding ADR-0004). Required, with no default, so a caller cannot forget the welcome.
     @MainActor
     @discardableResult
     static func handleActivation(
         _ event: ActivationEvent, presentation: AppPresentation, menuBar: MenuBarController?,
-        hasVisibleWindow: Bool, isLaunchActivation: Bool, showSettings: (@MainActor () -> Void)?
+        hasVisibleWindow: Bool, isLaunchActivation: Bool, showSettings: (@MainActor () -> Void)?,
+        bringWelcomeForward: (@MainActor () -> Void)?
     ) -> Bool {
         let fromMenuBarClick = event == .becameActive && (menuBar?.consumeOwnClickMark() ?? false)
         let facts = ActivationFacts(
@@ -614,11 +686,21 @@ enum AppComposition {
             hasVisibleWindow: hasVisibleWindow,
             launchFinished: showSettings != nil,
             activationFromMenuBarClick: fromMenuBarClick,
-            isLaunchActivation: isLaunchActivation
+            isLaunchActivation: isLaunchActivation,
+            welcomeIsOpen: bringWelcomeForward != nil
         )
-        guard ActivationResponse.showsSettingsWindow(for: event, facts), let showSettings else { return false }
-        showSettings()
-        return true
+        switch ActivationResponse.target(for: event, facts) {
+        case .none:
+            return false
+        case .settings:
+            guard let showSettings else { return false }
+            showSettings()
+            return true
+        case .welcome:
+            guard let bringWelcomeForward else { return false }
+            bringWelcomeForward()
+            return true
+        }
     }
 
     struct LaunchTail {
@@ -629,6 +711,11 @@ enum AppComposition {
         let appChromeModel: AppChromeSettingsModel
         /// Released by the quit path (global-hotkeys AC-09).
         let globalShortcuts: GlobalShortcutController
+        /// Where activations go while the welcome is open (first-run-onboarding AC-08).
+        let welcomePresenter: WelcomePresenter
+        /// The launch's offer of the welcome, answering whether it showed — carried so a test
+        /// through this exact function can await the decision instead of sleeping.
+        let welcomeOffered: Task<Bool, Never>
     }
 
     /// `wirePersistence` above, plus `installAppMenu`, as the ONE call
@@ -671,18 +758,20 @@ enum AppComposition {
         enrichmentStore: any SessionEnrichmentStoring,
         todayModel: TodayModel,
         appChrome: AppChromeDependencies,
-        globalShortcuts: GlobalShortcutDependencies
+        globalShortcuts: GlobalShortcutDependencies,
+        welcome: WelcomeDependencies
     ) async -> LaunchTail {
         let wiring = await wirePersistence(
             controller: controller, menuBar: menuBar, coordinator: coordinator,
             launchRestore: launchRestore, enrichmentStore: enrichmentStore, todayModel: todayModel,
-            appChrome: appChrome, globalShortcuts: globalShortcuts
+            appChrome: appChrome, globalShortcuts: globalShortcuts, welcome: welcome
         )
         let target = installAppMenu(windowController: wiring.settingsWindowController)
         return LaunchTail(
             lifecycleObserver: wiring.lifecycleObserver, settingsController: wiring.settingsController,
             settingsWindowController: wiring.settingsWindowController, settingsMenuTarget: target,
-            appChromeModel: wiring.appChromeModel, globalShortcuts: wiring.globalShortcuts
+            appChromeModel: wiring.appChromeModel, globalShortcuts: wiring.globalShortcuts,
+            welcomePresenter: wiring.welcomePresenter, welcomeOffered: wiring.welcomeOffered
         )
     }
 
@@ -1377,7 +1466,8 @@ final class AppDelegate: NSObject, NSApplicationDelegate {
                     loginItem: SystemLoginItem(),
                     presentation: ApplicationPresentation(application: NSApplication.shared)
                 ),
-                globalShortcuts: .system()
+                globalShortcuts: .system(),
+                welcome: .system(notifications: notificationAndSound.notifier)
             )
         }
     }
@@ -1426,7 +1516,8 @@ final class AppDelegate: NSObject, NSApplicationDelegate {
             // and popover windows cannot, so an open popover is not a "FocusBar window" here.
             hasVisibleWindow: app.windows.contains { $0.isVisible && $0.canBecomeMain },
             isLaunchActivation: isLaunchActivation,
-            showSettings: showSettings
+            showSettings: showSettings,
+            bringWelcomeForward: AppComposition.welcomeForward(launchTail?.welcomePresenter)
         )
     }
 
```

### 5.12 The pinning tests

**The rule over every combination** (`FirstLaunchDecisionTests`), and the classification that makes
a preference added later count by default:

```swift
// App/FocusBarTests/FirstLaunchDecisionTests.swift
    @Test("of every combination of the facts, exactly one is a first launch")
    func exactlyOneCombinationShowsTheWelcome() {
        var showing: [FirstLaunchFacts] = []
        var combinations = 0
        for storedData in [StoredDataFact.notRead, .unreachable, .holdsNoRecord, .holdsARecord] {
            for idle in [true, false] {
                for preference in [true, false] {
                    for finished in [true, false] {
                        combinations += 1
                        let facts = FirstLaunchFacts(
                            storedData: storedData, restoredTimerIsIdle: idle,
                            holdsAnyEngineerPreference: preference, welcomeFinished: finished)
                        if FirstLaunchDecision.showsWelcome(facts) { showing.append(facts) }
                    }
                }
            }
        }
        #expect(combinations == 32)
        #expect(showing == [FirstLaunchFacts(
            storedData: .holdsNoRecord, restoredTimerIsIdle: true,
            holdsAnyEngineerPreference: false, welcomeFinished: false)])
    }
```

```swift
// App/FocusBarTests/FirstLaunchDecisionTests.swift
    @Test("every key FocusBar defines is either an Engineer preference or named bookkeeping")
    func everyKeyIsClassified() {
        let bookkeeping: Set<String> = [
            FocusBarPreferenceKeys.notePromptBoundaryEstablished,
            FocusBarPreferenceKeys.notePromptBoundarySessionID,
            FocusBarPreferenceKeys.welcomeFinished,
        ]
        #expect(Set(FocusBarPreferenceKeys.engineerPreferenceKeys).union(bookkeeping) == Set(FocusBarPreferenceKeys.all))
        #expect(Set(FocusBarPreferenceKeys.engineerPreferenceKeys).isDisjoint(with: bookkeeping))
    }
```

**Every kind of the schema counts, each alone, next to a live snapshot**
(`LocalDataRecordReadTests`, FocusData). The seeders are checked against the schema, so a kind added
later fails here until it is seeded:

```swift
// Packages/FocusData/Tests/FocusDataTests/LocalDataRecordReadTests.swift
    @Test("one row of any other kind of the current schema is a record, each kind alone")
    func everyOtherKindCounts() async throws {
        // The kinds seeded below must be exactly the current schema less the live snapshot, so a
        // kind added by a later schema stage fails here until it is seeded — and, since the store
        // reads the same list, is counted there without that file changing.
        let seeded = Set(Self.seeders.map(\.kind))
        let expected = Set(SessionSchemaMigrationPlan.schemas.last!.models
            .map { String(describing: $0) }
            .filter { $0 != String(describing: StoredLiveSnapshot.self) })
        #expect(seeded == expected, "seeders out of step with the schema: \(seeded.symmetricDifference(expected))")

        for seeder in Self.seeders {
            try await withStore { container in
                let context = ModelContext(container)
                // A snapshot alongside, as a real store would have after any quit.
                context.insert(StoredLiveSnapshot(schemaVersion: 1, snapshotData: Data([1])))
                seeder.insert(context)
                try context.save()
                #expect(try await LocalDataStore(container: container).holdsAnyRecord(),
                        "\(seeder.kind) alone was not counted")
            }
        }
    }
```

**The cheap facts decide without the store read** (`WelcomePresenterTests`, F4). It fails with the
short-circuit removed (mutation run):

```swift
// App/FocusBarTests/WelcomePresenterTests.swift
    @Test("an Engineer preference, the welcome record or a restored session keeps it shut")
    func otherTracesKeepItShut() async {
        let preference = await Rig()
        preference.welcome.preferences.showsDockIcon = false   // saved at its default
        #expect(await preference.presenter.offerAtLaunch() == false)

        let finished = await Rig()
        finished.welcome.preferences.welcomeFinished = true
        #expect(await finished.presenter.offerAtLaunch() == false)

        let restored = await Rig()
        restored.welcome.session.start(focusDuration: .seconds(1500), title: nil)
        #expect(await restored.presenter.offerAtLaunch() == false)

        #expect(preference.windows.isEmpty && finished.windows.isEmpty && restored.windows.isEmpty)
        // Each decides without the store read (SAD §6; review 2026-12-20, F4).
        #expect(preference.recordReads == 0 && finished.recordReads == 0 && restored.recordReads == 0)
        #expect(await finished.presenter.gatherFacts().storedData == .notRead)
    }
```

**A stale read does not bring the button back** (`WelcomeModelOutcomeTests`, N1). It fails with the
ticket check removed (mutation run):

```swift
// App/FocusBarTests/WelcomeModelOutcomeTests.swift
    @Test("a row read begun before the Engineer answered does not bring the button back (AC-04; review 2026-12-20, N1)")
    func staleReadDoesNotOverwriteTheAnswer() async {
        let gate = GatedWelcomeNotifications()
        let rig = await WelcomeRig(notifications: gate)
        let model = rig.openWelcome()
        await model.loadNotificationState()
        #expect(model.offersNotificationButton, "sanity: not asked")

        gate.holdsReads = true
        let staleRead = Task { await model.loadNotificationState() }   // the window became key
        #expect(await eventually { gate.heldCount == 1 })
        gate.holdsReads = false
        await model.allowNotifications()
        #expect(model.notificationState == .allowed)

        gate.release(0)
        await staleRead.value
        #expect(model.notificationState == .allowed, "the read begun before the answer is dropped")
        #expect(!model.offersNotificationButton)
    }
```

**Return elsewhere ends nothing** (`WelcomeWindowControllerTests`, F1). It fails with the guard
removed (mutation run):

```swift
// App/FocusBarTests/WelcomeWindowControllerTests.swift
    @Test("Return pressed while another window is key ends nothing (review 2026-12-20, F1)")
    func returnElsewhereEndsNothing() async throws {
        let rig = await Rig()
        defer { rig.sut.close() }
        rig.sut.show()
        let window = try #require(rig.sut.window)
        // The default check is the window's own key state (the host makes a window key or not
        // depending on whether its app happens to be active, so that state is read, not assumed).
        #expect(window.isKeyForKeys(window) == window.isKeyWindow)
        window.isKeyForKeys = { _ in false }     // the settings window has the key focus
        #expect(!window.performKeyEquivalent(with: rig.returnKey(in: window)), "not handled here")
        try await Task.sleep(for: .milliseconds(50))
        #expect(rig.welcome.endings.isEmpty)
        #expect(rig.sut.isOpen)
    }
```

**Through the composed launch over an on-disk store** (`WelcomeCompositionTests`). The first test
proves the decision waits for the restore. The second goes through a real reset, then calls what the
wiring passed to the prompt. Replacing that callback with a no-op makes it fail (mutation run):

```swift
// App/FocusBarTests/WelcomeCompositionTests.swift
    @Test("a fresh store shows the welcome once, after the launch restore has returned, recording nothing (AC-01, AC-06)")
    func freshStoreShowsTheWelcome() async throws {
        let dir = try Self.tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let launch = try await Launch(dir: dir)
        defer { launch.tearDown() }

        #expect(await launch.offered)
        #expect(launch.windows.windows.count == 1)
        let window = try #require(launch.windows.last)
        #expect(window.shows == 1)
        #expect(launch.presenter.isOpen)
        let restored = try #require(launch.restoreReturned.at)
        let shown = try #require(window.shownAt)
        #expect(restored <= shown, "decided only once the restore had returned")
        #expect(launch.preferences.writes.isEmpty, "showing the welcome records nothing")
        #expect(window.model.opening.preset == .deepWork, "the welcome opens over the defaults in effect")
    }
```

```swift
// App/FocusBarTests/WelcomeCompositionTests.swift
    @Test("the reset prompt's done callback brings a fresh welcome over the defaults (AC-10)")
    func resetCallbackBringsAFreshWelcome() async throws {
        let dir = try Self.tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let launch = try await Launch(dir: dir, route: .wirePersistence)
        defer { launch.tearDown() }
        let wiring = try #require(launch.wiring)
        #expect(await launch.offered)
        let first = try #require(launch.windows.last)
        first.model.choices.showsDockIcon = true
        await first.model.start()
        #expect(launch.preferences.welcomeFinished && launch.preferences.showsDockIcon)
        await launch.recordFocus()

        guard case .confirm = await wiring.localDataReset.request() else {
            Issue.record("expected the reset to ask for confirmation"); return
        }
        #expect(await wiring.localDataReset.confirm() == .done)
        #expect(!launch.preferences.welcomeFinished, "the reset cleared the welcome record")
        // What the prompt calls once the done message is dismissed (`LocalDataResetPromptCallbackTests`).
        wiring.localDataResetPrompt.onResetDone()

        #expect(launch.windows.windows.count == 2)
        let fresh = try #require(launch.windows.last)
        #expect(fresh !== first && fresh.shows == 1)
        #expect(launch.presenter.isOpen)
        #expect(fresh.model.opening.showsDockIcon == false, "the fresh welcome snapshots the defaults")
        #expect(fresh.model.opening.preset == .deepWork)
    }
```

**The launch budget** (`WelcomeBudgetTests`). The sanity check that the store read decides keeps a
store that is not durable from passing the budget for the wrong reason:

```swift
// App/FocusBarTests/WelcomeBudgetTests.swift
    @Test("on a launch that is not a first launch, deciding not to show the welcome meets ≤ 20 ms p95")
    func decisionBudget() async throws {
        let iterations = 20
        let dir = try WelcomeCompositionTests.tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try await WelcomeCompositionTests.seedASession(in: dir)
        let launch = try await WelcomeCompositionTests.Launch(dir: dir)
        defer { launch.tearDown() }
        #expect(await launch.offered == false, "sanity: the launch's own offer decided not to show")
        // Sanity: what decides is the store read — an unreachable store would also show nothing,
        // without reading anything, and pass the budget for the wrong reason.
        #expect(await launch.presenter.gatherFacts().storedData == .holdsARecord)

        var samples: [Double] = []
        for i in 0...iterations {
            let start = ContinuousClock.now
            let showed = await launch.presenter.offerAtLaunch()
            let elapsed = ContinuousClock.now - start
            #expect(!showed)
            if i > 0 { samples.append(Self.milliseconds(elapsed)) }
        }
        #expect(launch.windows.windows.isEmpty)
        samples.sort()
        let p95 = samples[Int((Double(samples.count) * 0.95).rounded(.up)) - 1]
        print("BENCH welcome-decision p95_ms=\(String(format: "%.2f", p95)) max_ms=\(String(format: "%.2f", samples.last!)) n=\(samples.count)")
        #expect(p95 <= 20, "decision p95 \(p95) ms exceeds the 20 ms budget")
    }
```

---

## 6. Testing / QA

- **Counts:** FocusCore 89 (unchanged); FocusData **90**, up from 88; app bundle **1085**, up from
  988.
- **Gate command:** `make vet && make test`.
- **Red first — partly.** The session log records a red run for T1 (FocusData:
  `LocalDataStore` has no member `holdsAnyRecord`), T2 (the missing `FirstLaunchDecision` types), T4
  (the missing `WelcomeModel` types) and T9 (`extra argument 'onResetDone' in call`). T10's wiring
  was written before its tests. Its red evidence is two mutation runs: replacing `onResetDone` with
  a no-op fails `resetCallbackBringsAFreshWelcome`, and replacing `presentLoginMessage` with a no-op
  fails `refusedLoginOpensSettingsWithTheMessage`. **T3, T5, T6, T7 and T8 have no red run
  recorded** — this report does not claim them test-first. T11 is docs.
- **The review fixes** each have a test that fails without them:

  | Finding | Test | Red evidence |
  |---|---|---|
  | F1 Return handled while another window is key | `WelcomeWindowControllerTests.returnElsewhereEndsNothing` | mutation: removing the `isKeyForKeys` guard makes it fail |
  | F3 the row not re-read after a popover focus asked | `WelcomeWindowControllerTests.becomingKeyRereadsNotifications` | written with the fix; no recorded red run |
  | F4 the store read before the cheap facts | `WelcomePresenterTests.otherTracesKeepItShut` (`recordReads == 0`) | mutation: removing the short-circuit makes it fail |
  | N1 a stale read bringing the button back | `WelcomeModelOutcomeTests.staleReadDoesNotOverwriteTheAnswer` | mutation: removing the check makes it fail |
  | N3 an older read landing last | `WelcomeModelOutcomeTests.newerReadWins` | mutation: removing the ticket check fails it and `staleReadDoesNotOverwriteTheAnswer` |
  | N4 a second press while the request waits | `WelcomeModelOutcomeTests.secondPressWhileWaitingDoesNothing` | mutation: removing the in-flight guard makes it fail |
  | Full gate after T10 | `AppChromeFlowTests.popoverOpenAddsNoWork` | failed (`login.stateQueries` 1, expected 0): the welcome's opening snapshot reads open at login once, which is launch work. The test now awaits the launch's welcome decision before counting, as it awaits the restore; the budget was not loosened |

  F2 was accepted, F5 and N2 changed wording, F6 tightened existing tests.

- **Runs:**

  | Where | Tree | Result |
  |---|---|---|
  | Development machine | `30b2848` on the applied chain | exit 0 — FocusCore 89, FocusData 90, app bundle 1085 (1084 passed, 1 skipped), no test-host restart |
  | Development machine | `90cd0a7` on the feature branch | exit 0 — the same counts |
  | CI, PR #2 | `07e5884` — run 50636579606 | failure, on the reset budget only. FocusCore 89 passed. FocusData: 90 tests, 1 failed — `LocalDataRemovalBenchmarkTests` (`BENCH reset-removal` p95 2650.8 ms, budget 2 s). App bundle: 1085 tests — 1084 passed, 1 failed (`AppChromeBudgetTests.resetLatency`, `BENCH app-reset` p95 2492.3 ms), 0 skipped. Every first-run-onboarding test passed |
  | CI, PR #2 | `6e65af2` (this report's commit) — run 50638134321 | failure, on the reset budget only, as above: `BENCH reset-removal` p95 2607.2 ms, `BENCH app-reset` p95 2480.5 ms. App bundle 1085 — 1084 passed, 1 failed (`resetLatency`). Every first-run-onboarding test passed. Welcome budgets: shown 2.57 ms, decision p95 0.18 ms (max 0.24), Start applied 5.99 ms |

  `07e5884` and `6e65af2` add only docs to `90cd0a7`. Their `App` and `Packages` are
  byte-identical to `30b2848`'s. The one skip on the development machine predates this feature
  (`SettingsViewRenderingTests.toggleRealHostedCheckboxesReflectTheirOwnValues`); CI runs it.
  Development machine: Apple M4 Pro, macOS 27.3.

**Measured NFRs** (spec §6). The rule is: measured inside the gated suite on the CI runner; a
developer-machine figure is labelled and does not close the row.

| Aspect | Target | Measured |
|---|---|---|
| Welcome shown (AC-01) | ≤ 1 s from the launch restore returning to the welcome window being key | **CI: 1.86 ms** (run 50636579606, `BENCH welcome-shown`). Developer machine: 0.42 ms at `30b2848`, 0.30 ms at `90cd0a7`. Through `completeLaunchWiring` over an on-disk store. The span ends at the recording window's `show()`. The real window becoming key over other apps is **unmeasured** — the test host never orders a window front |
| Start applied (AC-02) | every changed choice in effect ≤ 1 s from Start; 0 writes of an unchanged choice | **CI: 4.33 ms** with all four choices changed, over an on-disk settings store (run 50636579606, `BENCH welcome-start-applied`). Developer machine: 3.52 ms and 4.18 ms. Zero writes for an unchanged Start: `WelcomeModelTests.unchangedStartWritesNothing` |
| Skip applies nothing (AC-03) | 0 writes and 0 permission requests after Skip, Escape or closing | `WelcomeModelTests.skipAppliesNothing` counts writes and requests after Skip. `WelcomeWindowControllerTests` routes Escape and the close button to the same `skip()` |
| Permission asked only on request (AC-04) | 0 requests without the button; exactly 1 with it | `NotificationManagerWelcomeTests` and `WelcomeModelOutcomeTests`, against a substitute notification centre. macOS's own prompt is **unmeasured** |
| Shown only on a first launch (AC-06, AC-13) | exactly on a first launch, over the launch-state matrix | `FirstLaunchDecisionTests`: all 32 combinations of the four facts, exactly one shows. `WelcomePresenterTests` adds open at login off, on and waiting for approval (decides nothing). `WelcomeCompositionTests` covers a fresh, a seeded and a non-durable store |
| Work added to a launch that is not a first launch | ≤ 20 ms p95, on an on-disk store holding data; the store read off the main thread | **CI: p95 0.16 ms, max 0.18 ms, n = 20** (run 50636579606, `BENCH welcome-decision`). Developer machine: p95 0.17 ms at `30b2848` (max 1.71 ms), 0.07 ms at `90cd0a7`. The read runs on `LocalDataStore`'s actor. A seeded store's launch is decided by the store read alone (sanity check in the test); a launch after the welcome was finished does not read the store at all (F4) |
| Fits the smallest supported display | whole welcome visible in 1280 × 800 less the menu bar | `WelcomeViewTests.fitsTheSmallestDisplay`: the page's fitting size, with the session line and the approval-needed detail shown, is at most 1280 × (800 − 37 − 28) pt, and does not depend on the size offered |
| Keyboard and VoiceOver (AC-01) | every control reachable by Tab and announced; Return starts, Escape skips | Distinct labels for every control (`WelcomeViewTests.labels`); Return and Escape at the window (`WelcomeWindowControllerTests`). **Tab reach and VoiceOver are unmeasured** — manual |

**Not this feature's row, observed on this PR's run.** `app-chrome-settings` spec §6 gives the
removal of all local data ≤ 2 s p95. On run 50636579606 FocusData's benchmark measured 2650.8 ms
and the app bundle's whole-reset benchmark 2492.3 ms; on the development machine the whole reset
measured 668.8 ms at `30b2848`. This part adds one read to `LocalDataStore` and changes nothing in
`removeAllLocalData()`. The budget is unchanged (§11).

---

## 7. Independent review

**Four clean-context rounds, PASS**
([`docs/features/first-run-onboarding/_review/review-2026-12-20.md`](../../../docs/features/first-run-onboarding/_review/review-2026-12-20.md)).

- **Round 1** reviewed the whole feature, T1–T11 (`b21acf3..193ffab`). It traced all five user
  stories and all 13 acceptance criteria to code and a test, and found **6 issues: 1 major, 4
  minor, 1 group of nits.**
- **Round 2** reviewed the fixes (`193ffab..c8b55be`): all six resolved, and **2 new nits** (N1, N2).
- **Round 3** reviewed round 2's fix (`c8b55be..38f9acb`): both resolved, and **1 new nit** (N3).
- **Round 4** reviewed round 3's fix (`38f9acb..86df546`): `REVIEW_CLEAN`, with one optional nit
  (N4), fixed in `90cd0a7`. That last fix was not itself re-reviewed.

| # | Severity | Defect | Fix |
|---|---|---|---|
| F1 | major | `WelcomeWindow.performKeyEquivalent` handled any plain Return without checking the window was key, so a Return committing a minutes field in a key settings window could start the welcome (and, through the page's keyboard shortcuts, an Escape skip it) | not key → `false` before anything handles the event; the check is the injectable `isKeyForKeys` |
| F2 | minor | With the Dock icon shown, any switch-in while the welcome is open brings it forward, also a click on a visible FocusBar window | **accepted** — AC-08 asks for the welcome also when the settings window is open, and the activation cannot tell that click from the app switcher; recorded in ADR-0004 and the user guide |
| F3 | minor | The notifications row was read once at opening, so a popover focus that spent the one-shot left a button that could no longer ask | `windowDidBecomeKey` re-reads the row; it never asks |
| F4 | minor | `gatherFacts()` said "cheap ones first" but awaited the store read before the preferences and never short-circuited | the store is read only when the rule says the cheap facts leave it open; otherwise `.notRead` |
| F5 | minor | The user guide and changelog said every behaviour was pinned by tests; keyboard reach, VoiceOver and the delegate routes are not | both narrowed; the clean-account checks gained those items |
| F6 | nits | The composition seed left the timer resting, so the store read was not what decided; a wrong AC citation; an unused rig parameter; `skipAppliesNothing` did not count permission requests | the seed cancels to idle and asserts it; the rest as listed |
| N1 | nit | The row's two writers each assign after an `await`; a read begun before the answer could land after it and bring the button back | writes ordered (reworked in N3) |
| N2 | nit | `isKeyForKeys`'s doc said the host never makes a window key | reworded: it may or may not |
| N3 | nit | The write counter let the first read to land win, so an older read could drop a fresher one | each read takes a ticket when it starts, the answer one when it arrives; only a newer ticket writes |
| N4 | optional nit | A second press while the request waits could land "not asked" just after the answer | `allowNotifications()` does nothing while its own request is in flight |

**Why it took four rounds.** F1 was the one defect a user would meet: AppKit offers key equivalents
to windows other than the key one, and the welcome is the first FocusBar window that sits beside
the settings window. N1, N3 and N4 were one class, found one layer at a time: the notifications
row has more than one writer, and each assigns after an `await`. F3's fix added a writer that can
overlap the button's answer.
N1's fix ordered writes but let the first to land win (N3). N3's ticket fix left one case, a second
press during the first request (N4). Each round's reviewer found the next case by reading the new
code against the doc's own promise, "the newest information wins".

---

## 8. Verification — it actually runs

**Run against the real app:** nothing. The app was not launched. Launching this build on the
development machine would open a window over the owner's apps and read and write their real store,
preferences and login items. On a Mac that already holds FocusBar data the welcome does not show at
all, so a real first launch needs a clean account.

**Covered by tests in the test host:**

- The first-launch rule over every combination; the store read against real on-disk stores of every
  kind; the presence check and the record.
- The composed launch through `completeLaunchWiring` over an on-disk store: a fresh store shows the
  welcome after the restore, a store holding a session or one that is not durable shows none.
- Start and Skip against substitutes for the preferences domain, the login item and the
  notification centre, and a real settings store; the open-at-login cases (refused, approval
  needed, changed in System Settings meanwhile); the rhythm that could not be saved.
- The real reset through the wiring, then the prompt's callback; the reopen routing and ⌘, with the
  welcome open.
- The real `WelcomeWindow` in the test host: its size, Return and Escape with injected key state,
  closing as Skip. It is never ordered in front of other apps.

**Deferred (honest)** — the user guide's
[clean-account checks](../../../docs/user-guide/first-launch.md#checks-still-to-run-on-a-clean-account),
all not run:

- **A real first launch:** the welcome key and in front of other apps, after the restore.
- **Tab through every control, and VoiceOver** reading each by what it does and its value.
- **Start and Skip against the real macOS services** — the Dock icon, open at login (including
  approval needed) and the global shortcuts.
- **macOS's own notification prompt** from the button, and the row's answer afterwards.
- **The Dock-icon, app-switcher and Spotlight routes** bringing the welcome forward. These run
  through the app delegate, which the test host skips.
- **Return in a settings-window field with the welcome open** ends nothing (F1).
- **Relaunch behaviour**: no welcome after Start or Skip; the welcome again after a quit with it
  open, while still a first launch.
- **The reset path** in the real app.
- **The upgrade from `v0.6.0`** on the dogfood Mac shows no welcome and changes nothing.
- **Spec §7's four KPIs** need the clean-account runs and the dogfood log.
- **The squashed commit ran on one host.** CI ran the feature branch, whose `App` and `Packages`
  are byte-identical to `30b2848`. The commit itself has not run on the CI runner.

---

## 9. Release status — **reviewed, PR open, not merged**

| Step | State |
|---|---|
| Implementation | ✅ T1–T11, `31e74d3` … `193ffab` on `sdd/first-run-onboarding` |
| Review | ✅ PASS, four rounds; fixes `c8b55be`, `38f9acb`, `86df546`, `90cd0a7`; record `07e5884` (§7) |
| Gate (`make vet && make test`) | ✅ at `30b2848` and `90cd0a7` on the development machine; CI on PR #2, runs 50636579606 (`07e5884`) and 50638134321 (`6e65af2`): red on `app-chrome-settings`' reset budget only (§6) |
| Changelog | ✅ `CHANGELOG.md` `[Unreleased]`; `docs/features/first-run-onboarding/changelog.md` |
| PR | ✅ PR #2, open, stacked on PR #1 (`global-hotkeys`) |
| Merge to `main` | — not merged; the owner's decision, after PR #1 |
| Tag | — none |
| Patch series | ✅ structure verified through this part (`verify-patch-series.sh --skip-gate`); earlier parts' gates not re-run |

- **Migration / rollback:** no schema change and no new entitlement. One new preference key,
  `first-run-onboarding.welcomeFinished`; absent reads as not finished. To roll back, revert; an
  earlier build ignores the key. An Engineer who upgrades to this build with any local data never
  sees the welcome, so rolling forward changes nothing for them.
- **About this part's commit:** `30b2848` carries the source change for `App` and `Packages` from
  `679112b` to the feature branch at `90cd0a7`. The feature changes no other source path
  (`project.yml`, `Makefile`), and `App` and `Packages` are byte-identical to `90cd0a7`.
  The feature branch was cut from `sdd/global-hotkeys` at `28b38e5`, whose `App` and `Packages`
  are byte-identical to `679112b`'s.

---

## 10. Evidence index

| Item | Value |
|------|-------|
| Milestone | Month 6 (`v1.0.0`), not released — `[Unreleased]` |
| Source commits | `31e74d3` … `193ffab` (T1–T11), `c8b55be`, `38f9acb`, `86df546`, `90cd0a7` on `sdd/first-run-onboarding` |
| This part's commit | `30b2848` (base `679112b`), 36 files, +3144 / −39 |
| **Archived patch** | [`../patches/part17.patch`](../patches/part17.patch) · [`../diffs/code.diff`](../diffs/code.diff) · [`../15-patch.md`](../15-patch.md) |
| Spec · SAD · ADRs | `docs/features/first-run-onboarding/` — `spec.md`, `sad.md`, `adr/0001`–`0005`, `CONTEXT.md` |
| Review record | `docs/features/first-run-onboarding/_review/review-2026-12-20.md` (PASS) |
| Task outcomes | `docs/features/first-run-onboarding/tasks/t1`–`t11` |
| User guide | `docs/user-guide/first-launch.md` |
| CI | PR #2 runs 50636579606, 50638134321 |
| Gate | `make vet && make test` → exit 0 — FocusCore 89, FocusData 90, app bundle 1085 (1084 passed, 1 skipped), no test-host restart |
| Benchmarks | `BENCH welcome-shown`, `BENCH welcome-decision` (`WelcomeBudgetTests`); `BENCH welcome-start-applied` (`WelcomeModelOutcomeTests`) |

---

## 11. Known issues & what's next

**Owed from this part:**

- **Nothing of it was seen in the running app.** The checks under §8 "Deferred" need a manual pass on
  a clean account before the release is tagged.
- **T3, T5, T6, T7 and T8 have no recorded red run**, and T10's tests were written after its wiring
  (mutation-checked instead).
- **N4's fix was not re-reviewed.** Round 4 was clean apart from it; the fix and its test landed
  after.
- **The delegate's two welcome lines run in no test** — the `welcome: .system(...)` argument and the
  `bringWelcomeForward` passed from `respondToActivation` — as for the rest of
  `applicationDidFinishLaunching`.
- **A click on a visible FocusBar window brings the welcome forward** while it is open and the Dock
  icon is shown (F2, accepted in ADR-0004).
- **The welcome does not follow a change made in System Settings while it is open** (spec AC-05):
  the switch keeps what it showed, and Start does not undo the change.
- **The reset budget is flaky on the public repository's CI runner.** On both of this part's PR
  runs both reset benchmarks failed their 2 s budget (FocusData removal p95 2650.8 and 2607.2 ms,
  whole reset 2492.3 and 2480.5 ms). On PR #1 the removal failed in five of six runs that reached it. The budget belongs to
  `app-chrome-settings` spec §6 and was not changed. What a run that fails only on it should mean
  is the owner's decision.

**Carried forward from the preceding parts, still open:**

- **Nothing of `global-hotkeys` was seen in the running app** — real presses from another app, the
  confirmation over a full-screen app, VoiceOver, protected typing ("may not work" until checked),
  a non-US layout, no permission prompt, a system-shortcut clash. **The real adapter is unmeasured
  and untested** (`SystemHotKeyRegistrar`, `SystemKeyLabelProvider`). **Its T6 has no recorded red
  run.** **A press during a wake's catch-up waits up to 2 s, then is refused.** **The app bundle's
  `BENCH` lines come from a separate CI step**, and `.github/workflows/ci.yml` is outside the patch
  sequence.
- **Nothing of `app-chrome-settings` was seen in the running app** — the Dock icon, a real login,
  the approval path, VoiceOver on the menu-bar item, a notification click with the Dock icon on,
  Escape on the reset confirmation, a Finder launch with the Dock icon on. **Its round-2 fixes were
  not independently re-reviewed.** **A ⌘-Tab switch-in within 2 s of the launch opens nothing.**
  **A quit during a reset can take up to 20 s.** **A settings commit that hangs blocks a reset.**
  **The completeness test names `SchemaV4`.**
- **No independent review** of the fixes in the three parts before that (the note prompt's read and
  the retried task name; the three debts; the five real-app fixes of `v0.5.0`). **None of those
  code fixes was seen in the running app.**
- **The note prompt still reads the whole history on every popover open**, about 23 ms per 1000
  sessions on the development machine. **A production conformer of `SessionEnrichmentStoring` that
  does not override `resolvedSessionIDs`** falls back to one read per session unnoticed.
  **Kept task names are lost on quit.**
- **The 2000 ms upgrade budget is not enforced at runtime**; **launch blocks the main thread for up
  to 10 s** on a hung store open; **an abandoned open keeps running**; **only the note has an exit
  test.**
- **Other views were not audited** for content that takes the size it is offered; **the settings
  window does not scroll**; **the global mouse monitor** rests on the owner's run, not a test;
  **the note prompt names an untitled session "your last focus", in quotes**; **`menu-bar-mvp`
  AC-08's wording is the author's.**
- **The author-default decisions of `today-worklog`** remain open to the owner — first among them,
  overtime inflated by a sleeping Mac counts towards the day's total.
- **The suite was not audited for sleeper-double races** beyond the two fixed before.
- **Toggle render sites are proven in CI only**, and a count only a bridging host can check can go
  stale unnoticed.
- **Why CI was red from August is not known.** **`.github/workflows/ci.yml` is outside the patch
  sequence.**
- **The report contract's later-part check does not run on the development machine** (`rg` is not
  installed there, and the script passes without it).
- **The VoiceOver pass.** Owed since Part 1, now including the welcome.
- **Unmeasured:** notification delivery latency; the Today side's drawing time; the real
  pasteboard write's duration; the `SchemaV3 → SchemaV4` migration's duration; settings-window
  first paint; the Dock icon's appearance; the system hot-key service's delivery and registration;
  the welcome window becoming key over other apps (this part).
- **Untestable seams, accepted:** the notification delegate method bodies, the focus picker's
  rendered start buttons, the note prompt's Save click, the `AppDelegate` activation and launch
  callbacks, the alert's modal key handling, the system hot-key adapter and the real layout lookup.
  This part adds the welcome's two delegate lines.
- **Dogfood KPIs:** session-flow's and today-worklog's 14-day windows have not run — `v0.5.0` was
  tagged without its; the `v0.2.0` KPI is unmet. Tags `v0.2.0` and `v0.3.0` do not exist.
- **The app-bundle wall-clock benchmarks are not isolated from cross-suite interleaving.** This now
  includes `BENCH welcome-shown`, `BENCH welcome-decision` and `BENCH welcome-start-applied`.
- **settings-presets AC-12 residency test residuals**; **`session-persistence` spec §8 open
  questions** (F18, F19, F20/F63, F161); **two FocusBar instances at once remains undefined**, now
  including which of them shows the welcome.

**Cleared in this part:** none of the carried items. `global-hotkeys` §8's open question — whether
the shortcuts should be off by default and offered by onboarding — is answered by this part's spec:
they stay on by default, and the welcome offers the switch.

Restated from the preceding parts' §11 and not re-verified item by item. Nothing in this part's diff
touches them except where noted above.
