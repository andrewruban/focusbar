---
status: Draft
owner: "Andrii R"
reviewers: ["Tech Lead", "Security Lead"]
updated_at: "2026-12-20"
feature_size: "M"
target_surfaces: [desktop-app]
---

# Software Architecture Document — first-run-onboarding

## 1. Introduction and goals

**Intent.** Give FocusBar one welcome window that opens on its own on a first launch only — a launch
that can reach its stored data and finds no local data and no record of the welcome — and right
after a successful reset of local data (spec §1, §2). It says where FocusBar lives and how to reach
it when the menu bar hides the item, and offers a preset, the Dock icon, open at login and the
global shortcuts, plus a button that asks macOS for notification permission there and then. Start
applies only the choices the Engineer changed, through the same owners the settings window uses;
Skip, Escape and closing the window apply nothing. Anything chosen that does not take effect is
reported by opening the settings window. An Engineer who has used FocusBar never sees it.

**Top-3 quality goals (full scenarios in §10):**

1. **Consent and honesty** — nothing is turned on, asked or written that the Engineer did not choose
   in the welcome, and every row shows what macOS reports (spec AC-03, AC-04, AC-05, AC-12).
2. **A correct first-launch decision** — the welcome shows exactly on a first launch: never to an
   Engineer with local data, never in a launch whose store cannot be opened, never twice (spec
   AC-06, AC-13).
3. **Reachable by everyone** — the welcome takes focus on a first launch, fits the smallest supported
   display, is fully usable by keyboard and VoiceOver, and can always be brought back to the front
   (spec AC-01, AC-08).

**Stakeholders.**

| Role | Interest | Sign-off owner? |
|---|---|---|
| Engineer | Sets FocusBar up once without hunting for the settings window; never nagged again | No |
| Andrii R (owner) | Every author's decision in spec §1 and here can be reopened | Yes |
| Tech Lead | SAD approval; the store reached only through the coordinator; `FocusCore` untouched | Yes |
| App Review (external) | No launch at login without consent (2.4.5(iii)); no placeholder controls | No |

<!-- Decision overrides (¶4) — none. -->

## 2. Constraints

**Technical.**
- Swift 6 language mode, macOS 14.0+ deployment target, Xcode 26.x (CI `macos-26`).
- SwiftUI views over `@Observable` models; AppKit for windows and activation (`NSWindow`,
  `NSApplication.activate`). XcodeGen generates the project from `project.yml`.
- SwiftData store behind `Packages/FocusData`; the app reaches it only through
  `SessionPersistenceCoordinator` (CLAUDE.md). `Packages/FocusCore`'s public API is frozen.
- The app-chrome preferences (Dock icon, menu-bar title format, global shortcuts switch, note-prompt
  bookkeeping) live in the preferences domain, outside the store (`app-chrome-settings` ADR-0001,
  `global-hotkeys` ADR-0005); a reset clears every key in `FocusBarPreferenceKeys.all`.
- FocusBar is an agent app (`LSUIElement`); with the Dock icon off it has no app-switcher entry.
- No third-party dependencies; App Sandbox on; no network.

**Organisational.**
- Month 6 slice 3 of 4; the author works under the owner's standing instruction (2026-12-17) to take
  the recommended option, and the owner's 2026-12-20 instruction to keep going until the app is
  ready. Merge to `main` and tags stay the owner's decision.
- Stacked on `sdd/global-hotkeys` (PR #1, not yet merged): this slice uses its shortcuts model.

**Conventions.**
- The gate is `make vet && make test` (packages and the app bundle).
- Tests use Swift Testing; models and pure functions over live view trees; system services behind
  protocols with test doubles (`LoginItemControlling`, `PresentationApplying`,
  `UserNotificationCentering`, `AppChromePreferenceStoring`).
- Comments cite symbols, never line numbers; commits carry `SDD-Task` / `SDD-AC` trailers.

**Regulatory.**
- App Review Guideline 2.4.5(iii): no launch at login without consent. Apple HIG (Onboarding,
  Privacy): onboarding optional, a skipped flow not shown again, permission asked in context.

## 3. Context and scope

FocusBar is a single-user, local-only menu-bar timer. This feature adds one window and one record;
its boundaries are the macOS services whose truth FocusBar must show rather than remember —
notification permission and open at login — and the window server that decides which window is in
front of an agent app.

<!-- brownfield: explorer scan 2026-12-20 — no first-launch flag exists; the closest is the
note-prompt boundary bookkeeping in the preferences domain. Launch wiring in
`AppComposition.completeLaunchWiring` / `wirePersistence`; reset re-seed in
`LocalDataReset.reseedFirstLaunchState`; activation rule in `ActivationResponse`. A fresh install
writes nothing to the store at launch (`loadSettingsAtLaunch` "no row yet", `restore()` with no
snapshot), but every quit saves a live snapshot, idle included (`flushBeforeExit`), and closing the
settings window saves the rhythm shown in it even when unchanged (`SettingsController.commitOnClose`);
the preference getters cannot tell "never set" from "set back to the default". -->

**External systems (in / out):**

| Actor or system | Type | Interaction |
|---|---|---|
| Engineer | Person | Reads the welcome, changes choices, chooses Start or Skip; comes back to FocusBar from Finder, the Dock or the app switcher |
| macOS notification centre | System (external) | Reports the permission state; shows its own permission request when the Engineer asks |
| macOS login items service | System (external) | Reports and changes open at login; may require approval in System Settings |
| macOS window server | System (external) | Activates FocusBar and orders its windows; sends a reopen when FocusBar is opened again |
| macOS accessibility | System (external) | VoiceOver reads the welcome's controls |

**C4 Context (L1):**

```mermaid
C4Context
    title first-run-onboarding — System Context

    Person(engineer, "Engineer", "Installs FocusBar and opens it for the first time")
    System(focusbar, "FocusBar", "Menu-bar timer that shows a welcome on a first launch")
    System_Ext(notify, "macOS notification centre", "Permission state and request")
    System_Ext(login, "macOS login items service", "Open at login, approval")
    System_Ext(windows, "macOS window server", "Activation, window order, reopen")
    System_Ext(ax, "macOS accessibility", "VoiceOver")

    Rel(engineer, focusbar, "Chooses in the welcome, Start or Skip")
    Rel(focusbar, notify, "Reads permission, asks only on the button")
    Rel(focusbar, login, "Reads state, asks to change it on Start")
    Rel(windows, focusbar, "Delivers activation and reopen")
    Rel(focusbar, ax, "Exposes labelled controls")
```

## 4. Solution strategy

**Target surface.** `desktop-app` — the existing FocusBar app target; no new surface. UI architecture
unchanged: a SwiftUI view over an `@Observable` model, hosted in an AppKit window like the settings
window. Inline: one surface, no alternatives worth an ADR.

**Top strategic choices (the seeds for ADRs):**

1. **A first launch is decided from facts, after the launch restore** — a pure decision over five
   facts: the store was opened durably; it holds no record of any kind of the current schema other
   than the live snapshot, which every quit writes; the restore left the timer idle; the preferences
   domain holds no Engineer preference (a presence check — bookkeeping excluded); no welcome record.
   The facts are read after `restore()` returns, through the coordinator, the controller and the
   preference store (ADR-0001).
2. **The welcome record lives in the preferences domain** — one key added to
   `FocusBarPreferenceKeys.all`, so a reset clears it with the other preferences and no schema stage
   is needed (ADR-0002).
3. **Snapshot, diff and apply through the existing owners** — the welcome model snapshots what is in
   effect when it opens; Start computes which choices differ and applies only those, through the
   owners the settings window already drives (`SettingsController` and the coordinator's settings
   commit for the rhythm, `AppChromeSettingsModel` for the Dock icon and open at login,
   `GlobalShortcutsSettingsModel` for the shortcuts). "The same setting the settings window shows"
   then holds by construction (ADR-0003).
4. **One presenter owns when the welcome shows, which window comes forward, and the record** — at
   launch (the decision of ADR-0001), after a successful reset once its outcome message is dismissed,
   and on every activation that would bring the settings window forward while the welcome is open.
   The activation rule gains a `welcomeIsOpen` fact and a target, so the routing is a table, not a
   branch hidden in the delegate; the presenter writes the welcome record on the window's end
   callback, for every way of ending (ADR-0004).
5. **Notifications are a request, not a preference** — the welcome asks `NotificationManager`,
   which spends the same one-shot request a focus start would; the row shows the authorization
   state macOS reports (ADR-0005).

**Fixed by the spec, inline (no ADR).** A choice that did not take effect — open at login refused or
waiting for approval, the rhythm not saved — closes the welcome and opens the settings window, which
already shows each state with its message (spec §1, AC-05, AC-07). The open-at-login row reuses
`AppChromeSettingsModel.loginItemMessage`; the rhythm notice is the coordinator's existing
`.settingsWriteFailure`.

## 5. Building block view

The app keeps its layering: system services behind app-layer protocols, models in `@Observable`
classes on the main actor, views in SwiftUI, windows in AppKit, the store only behind the
coordinator. New code lives in `App/FocusBar/Onboarding/`.

| Building block | Kind | Responsibility |
|---|---|---|
| `FirstLaunchFacts`, `FirstLaunchDecision` | value types (new) | The five facts and the pure rule `showsWelcome(facts)` (ADR-0001) |
| `AppChromePreferenceStoring.welcomeFinished` | preference key (new) | The welcome record; its key listed in `FocusBarPreferenceKeys.all` (ADR-0002) |
| `AppChromePreferenceStoring.holdsAnyEngineerPreference` | preference presence check (new) | Whether any key of `FocusBarPreferenceKeys.all` other than the note-prompt bookkeeping and the welcome record is present, whatever its value (ADR-0001) |
| `LocalDataResetting.holdsAnyRecord()` / `LocalDataStore` | FocusData (extended) | Whether any row of any kind of the current schema other than the live snapshot exists — the reset's own kind list, less the snapshot every quit writes |
| `SessionPersistenceCoordinator.holdsAnyRecord()` | app (extended) | The only path to that read; throws when the store cannot be reached |
| `WelcomeModel` | `@Observable` model (new) | Snapshot at open, the Engineer's choices, `start()` / `skip()` ending through one callback, the session-in-progress line, the notification row, the shortcut rows (ADR-0003, ADR-0005) |
| `WelcomeView` | SwiftUI view (new) | One page: where FocusBar lives, presets, three switches, notifications row, Start / Skip |
| `WelcomeWindowController` | AppKit (new) | The window: fitted size, Return/Escape, close as Skip, show with activation, bring to front |
| `WelcomePresenter` | app (new) | Shows at launch (decision), after a reset, routes activations while open, writes the welcome record on every ending (ADR-0004) |
| `ActivationFacts` / `ActivationResponse` | app (extended) | Gains `welcomeIsOpen` and a target (`none`, `settings`, `welcome`) for reopen and switch-in |
| `NotificationManager` | app (extended) | `permissionState()` and `requestPermissionFromWelcome()` sharing the one-shot (ADR-0005) |
| `LocalDataResetPrompt` | app (extended) | Calls back once a successful reset's outcome message is dismissed |
| `AppComposition` / `AppDelegate` | composition (extended) | Builds the presenter in the launch wiring; carries it in `LaunchTail`; routes activations |

**C4 Container (L2):**

```mermaid
C4Container
    title first-run-onboarding — containers inside FocusBar

    Person(engineer, "Engineer", "First-time user")
    System_Boundary(app, "FocusBar app") {
        Container(presenter, "WelcomePresenter", "Swift, main actor", "When the welcome shows, which window comes forward")
        Container(welcome, "Welcome window", "SwiftUI in AppKit window", "WelcomeView over WelcomeModel")
        Container(owners, "Settings owners", "Swift, main actor", "SettingsController, AppChromeSettingsModel, GlobalShortcutsSettingsModel")
        Container(coordinator, "SessionPersistenceCoordinator", "Swift, main actor", "Only path to the store")
        Container(notifier, "NotificationManager", "Swift, main actor", "Permission state and one-shot request")
        Container(settingsWindow, "Settings window", "SwiftUI in AppKit window", "Shows what is in effect and why")
        ContainerDb(store, "Stored data", "FocusData over SwiftData", "History, rhythm, sound, worklog, snapshot")
        ContainerDb(prefs, "Preferences domain", "User defaults", "Dock, format, shortcuts, welcome record")
    }
    System_Ext(macos, "macOS services", "Notifications, login items, window server")

    Rel(engineer, welcome, "Chooses, Start or Skip")
    Rel(presenter, coordinator, "Reads whether any record exists")
    Rel(presenter, prefs, "Reads preferences, writes the welcome record")
    Rel(presenter, welcome, "Shows, brings forward, hears its end")
    Rel(welcome, owners, "Applies changed choices on Start")
    Rel(welcome, notifier, "Asks for permission on the button")
    Rel(welcome, settingsWindow, "Opens it when a choice did not take effect")
    Rel(owners, coordinator, "Commits the rhythm")
    Rel(owners, prefs, "Writes Dock and shortcuts")
    Rel(coordinator, store, "Reads and writes")
    Rel(owners, macos, "Changes open at login")
    Rel(notifier, macos, "Requests permission")
```

## 6. Runtime view

Two seed flows; `sequences` adds the rest.

### A first launch, Start with changes

```mermaid
sequenceDiagram
    actor engineer as Engineer
    participant app as AppDelegate / AppComposition
    participant presenter as WelcomePresenter
    participant coordinator as SessionPersistenceCoordinator
    participant prefs as Preferences domain
    participant model as WelcomeModel
    participant owners as Settings owners

    Note over app: launch restore has returned, timer idle
    app->>presenter: offer welcome at launch
    presenter->>prefs: welcome record? any Engineer preference present?
    presenter->>coordinator: holds any record besides the live snapshot?
    coordinator-->>presenter: no
    presenter->>model: snapshot what is in effect
    presenter->>engineer: welcome in front, key
    engineer->>model: picks Classic, turns the Dock icon on, Start
    model->>owners: commit Classic's rhythm, show Dock icon
    owners-->>model: both took effect
    model->>presenter: ended by Start
    presenter->>prefs: welcome finished
    presenter->>engineer: welcome closed
```

### A launch that is not a first launch

```mermaid
sequenceDiagram
    participant app as AppDelegate / AppComposition
    participant presenter as WelcomePresenter
    participant prefs as Preferences domain
    participant coordinator as SessionPersistenceCoordinator

    Note over app: launch restore has returned
    app->>presenter: offer welcome at launch
    presenter->>prefs: welcome record? any Engineer preference present?
    alt record present, an Engineer preference present, or a session restored
        presenter-->>app: nothing to show
    else store not durable
        presenter-->>app: nothing to show, nothing recorded
    else
        presenter->>coordinator: holds any record besides the live snapshot?
        coordinator-->>presenter: yes
        presenter-->>app: nothing to show
    end
```

### Flows added by `sequences`

Added 2026-12-20, one per remaining runtime path of spec §4–§5; the two seed flows above are
unchanged. Participants are the building blocks of §5.

### Skip, Escape or closing the window

```mermaid
sequenceDiagram
    actor engineer as Engineer
    participant window as WelcomeWindowController
    participant model as WelcomeModel
    participant presenter as WelcomePresenter
    participant prefs as Preferences domain

    Note over engineer,window: the welcome is open, choices may have been changed
    alt Skip button or Escape
        engineer->>model: skip
    else red close button or the close command
        engineer->>window: close
        window->>model: skip
    end
    model->>presenter: ended by Skip, nothing applied
    presenter->>prefs: welcome finished
    presenter->>window: close
    Note over model: no owner called, no permission request, no login change
```

### Allowing notifications from the welcome

```mermaid
sequenceDiagram
    actor engineer as Engineer
    participant model as WelcomeModel
    participant notifier as NotificationManager
    participant macos as macOS notification centre

    model->>notifier: permission state when the welcome opens
    alt not asked yet
        notifier-->>model: not asked
        engineer->>model: chooses the allow button
        model->>notifier: request from the welcome
        Note over notifier: spends the launch's one-shot before awaiting
        notifier->>macos: request authorization
        macos->>engineer: macOS's own request
        engineer->>macos: allows or declines
        macos-->>notifier: answer
        notifier-->>model: allowed or denied
        model->>engineer: row shows macOS's answer, where to change it if off
    else already answered, for example after a reset
        notifier-->>model: allowed or denied
        model->>engineer: row shows that answer, no button
    end
    Note over notifier: a later focus start in this launch does not ask again
```

### Start when a choice does not take effect

```mermaid
sequenceDiagram
    actor engineer as Engineer
    participant model as WelcomeModel
    participant owners as Settings owners
    participant macos as macOS login items service
    participant coordinator as SessionPersistenceCoordinator
    participant presenter as WelcomePresenter
    participant settings as Settings window

    engineer->>model: changed preset and open at login, Start
    model->>owners: commit the preset's rhythm
    owners->>coordinator: commit settings
    alt store refuses the write
        coordinator-->>owners: not saved, rhythm-not-saved notice queued
        Note over owners: the preset runs for this launch only
    else saved
        coordinator-->>owners: saved
    end
    model->>owners: read macOS's login state now
    alt switch differs from the opening and the current state
        owners->>macos: turn open at login on or off
        macos-->>owners: done, approval needed, or refused
    end
    model->>presenter: ended by Start, with what did not take effect
    presenter->>presenter: write the welcome record
    alt everything took effect
        presenter->>engineer: welcome closed, nothing else opens
    else rhythm not saved, login refused, or approval needed
        presenter->>settings: show
        settings->>engineer: each message where that setting is shown
    end
```

### Start with the settings window open, and the shortcuts switch

```mermaid
sequenceDiagram
    actor engineer as Engineer
    participant model as WelcomeModel
    participant owners as Settings owners
    participant settings as Settings window

    Note over model: opening snapshot taken when the welcome opened
    engineer->>settings: turns the Dock icon on, edits the rhythm without closing
    engineer->>model: picks Sprint, turns the shortcuts off, Start
    model->>model: changed against the snapshot: preset, shortcuts
    model->>owners: commit Sprint's rhythm
    alt the settings window holds unsaved rhythm edits
        model->>owners: replace the four staged numbers with Sprint's
        owners->>settings: shows Sprint, its later save keeps it
    end
    model->>owners: shortcuts off
    Note over owners: both combinations released
    Note over owners: the Dock icon stays on, the welcome did not change it
```

### Coming back to FocusBar while the welcome is open

```mermaid
sequenceDiagram
    actor engineer as Engineer
    participant macos as macOS window server
    participant app as AppDelegate
    participant rule as ActivationResponse
    participant presenter as WelcomePresenter

    Note over engineer: the welcome is behind another app
    alt opens FocusBar again from Finder, Launchpad or Spotlight
        macos->>app: reopen
    else Dock icon click or the app switcher, with the Dock icon shown
        macos->>app: became active
    end
    app->>rule: event and facts, welcome open
    alt not FocusBar's own menu-bar or notification click
        rule-->>app: welcome
        app->>presenter: bring the welcome to the front
        presenter->>engineer: welcome in front, choices kept
    else own menu-bar click
        rule-->>app: none
        Note over app: the popover opens as usual
    end
```

### A session in progress while the welcome is open

```mermaid
sequenceDiagram
    actor engineer as Engineer
    participant model as WelcomeModel
    participant controller as SessionController
    participant owners as Settings owners

    engineer->>controller: starts a focus from the popover or a shortcut
    controller-->>model: state is a session in progress
    model->>engineer: line next to the presets, a new preset applies from the next segment
    alt Engineer chooses Start with another preset
        model->>owners: commit the preset's rhythm
        Note over controller: running segment keeps its length, next one uses the preset
    else the session ends or rests first
        controller-->>model: idle or resting
        model->>engineer: the line disappears
    end
```

### A reset brings the welcome back

```mermaid
sequenceDiagram
    actor engineer as Engineer
    participant prompt as LocalDataResetPrompt
    participant reset as LocalDataReset
    participant presenter as WelcomePresenter

    engineer->>prompt: confirms the reset in the settings window
    prompt->>reset: confirm
    alt done, or done with open at login still on
        reset-->>prompt: done
        Note over reset: welcome record cleared with the other preferences
        prompt->>engineer: the reset is done message
        engineer->>prompt: dismisses it
        prompt->>presenter: show after reset
        presenter->>engineer: welcome in front of the settings window, defaults, login as macOS reports
    else failed or refused
        reset-->>prompt: not reset
        prompt->>engineer: the not-reset message
        Note over presenter: the welcome does not open
    end
```

### Quitting with the welcome open

```mermaid
sequenceDiagram
    actor engineer as Engineer
    participant app as AppDelegate / AppComposition
    participant coordinator as SessionPersistenceCoordinator
    participant presenter as WelcomePresenter

    Note over engineer: the welcome is open, not finished
    engineer->>app: quits
    app->>coordinator: flush before exit
    Note over coordinator: saves the idle live snapshot, bookkeeping
    Note over presenter: no welcome record written
    engineer->>app: opens FocusBar again
    app->>presenter: offer welcome at launch
    alt the Engineer recorded or changed nothing while it was open
        presenter->>engineer: the welcome opens again
    else something was recorded or changed
        Note over presenter: not a first launch, nothing opens
    end
```

### Coverage

| Spec item | Where it is shown |
|---|---|
| US-01 Set FocusBar up in one step | A first launch, Start with changes · Start when a choice does not take effect · Start with the settings window open |
| US-02 Skip it and start | Skip, Escape or closing the window |
| US-03 Know where FocusBar lives | A first launch (the welcome's content) · Coming back while the welcome is open |
| US-04 Decide permissions and startup myself | Allowing notifications · Start when a choice does not take effect |
| US-05 Never see it again unless I start over | A launch that is not a first launch · A reset brings the welcome back · Quitting with the welcome open |
| AC-01 | A first launch, Start with changes (welcome in front, key); the welcome's content is static — non-runtime, verified by the view's tests |
| AC-02 | A first launch, Start with changes |
| AC-03 | Skip, Escape or closing the window |
| AC-04 | Allowing notifications from the welcome |
| AC-05 | Start when a choice does not take effect (login branch) |
| AC-06 | A launch that is not a first launch · Quitting with the welcome open |
| AC-07 | Start when a choice does not take effect (store branch) |
| AC-08 | Coming back to FocusBar while the welcome is open |
| AC-09 | A session in progress while the welcome is open |
| AC-10 | A reset brings the welcome back |
| AC-11 | Start with the settings window open, and the shortcuts switch (release); unavailable labels are static — verified by the view's tests |
| AC-12 | Start with the settings window open, and the shortcuts switch |
| AC-13 | A launch that is not a first launch (record or preference branch) |

## 7. Deployment view

<!-- N/A: no deployment change — the welcome ships inside the existing app bundle; no new
entitlement, permission string or build setting. -->

## 8. Crosscutting concepts

- **Concurrency.** Every new type is `@MainActor`; the one store read (`holdsAnyLocalData`) runs on
  the `LocalDataStore` actor and is awaited, so the main thread never blocks on disk.
- **Activation of an agent app.** The welcome window is made key with `NSApplication.activate` only
  when the presenter shows it (launch, reset) or brings it forward (activation routing); this is the
  one sanctioned exception to `app-chrome-settings` AC-06b. The activation closure is injectable, as
  in `SettingsWindowController`, so tests never activate the test host.
- **Accessibility.** Every control carries a label and a value; Start is the default action
  (Return), Skip the cancel action (Escape); the window's title is announced. No custom drawing.
- **Errors.** No error is swallowed silently: a failed rhythm commit is the coordinator's existing
  `.settingsWriteFailure` notice, a refused login change is `AppChromeSettingsModel`'s existing
  message; the welcome reports both by opening the settings window (§4, fixed by the spec). A store
  read that throws during the decision counts as "not reachable" — nothing shown, nothing recorded.
- **Testing seams.** The decision is a pure function; the model takes its owners and ports by
  protocol or closure; the window controller takes an activation closure; the presenter takes a
  window factory. Nothing in the gate shows a real window or a real system prompt.
- **Privacy.** The welcome shows no stored text; the one new record is a Boolean.

## 9. Architecture decisions

| # | Title | Status |
|---|---|---|
| [0001](adr/0001-decide-a-first-launch-after-the-restore-from-records-the-restored-state-and-engineer-preferences.md) | Decide a first launch after the restore, from records, the restored state and Engineer preferences | Accepted |
| [0002](adr/0002-keep-the-welcome-record-in-the-preferences-domain-cleared-by-the-reset.md) | Keep the welcome record in the preferences domain, cleared by the reset | Accepted |
| [0003](adr/0003-apply-only-changed-choices-against-the-opening-snapshot-through-the-settings-owners.md) | Apply only changed choices, against the opening snapshot, through the settings owners | Accepted |
| [0004](adr/0004-one-presenter-shows-the-welcome-and-routes-activations-to-it-while-open.md) | One presenter shows the welcome and routes activations to it while open | Accepted |
| [0005](adr/0005-ask-for-notification-permission-through-the-shared-one-shot-request.md) | Ask for notification permission through the shared one-shot request | Accepted |

The critic pass (2026-12-20) removed a sixth ADR — reporting a failed choice by opening the settings
window — as fixed by the spec; it is recorded inline in §4.

## 10. Quality requirements

| Scenario | When | Then | How verified |
|---|---|---|---|
| Welcome shown (spec §6, AC-01) | A first launch's restore returns | The welcome window is key within ≤ 1 s from the launch restore returning to the welcome window being key | In-suite test of the launch wiring with an injected clock, on the CI runner |
| Start applied (spec §6, AC-02) | The Engineer changes choices and chooses Start | Every changed choice in effect ≤ 1 s from Start; 0 writes of a choice whose value at Start equals the one shown when the welcome opened | Test with substitutes for the preference store, the login service and the settings store, counting writes |
| Skip applies nothing (spec §6, AC-03) | Skip, Escape or closing the window | 0 settings, preference or login writes and 0 permission requests | Same substitutes, over the three ways of ending |
| Permission on request only (spec §6, AC-04) | The welcome is open | 0 permission requests made by the welcome unless the button is chosen; exactly 1 when it is | Test with a substitute for the notification centre |
| Shown only on a first launch (spec §6, AC-06, AC-13) | Any launch | The welcome shown exactly when it is a first launch, over every combination of: welcome recorded or not, each kind of local data present or absent, stored data reachable or not, and open at login off, on or waiting for approval (which decides nothing) | Unit test over the launch-state matrix, including an idle live snapshot (bookkeeping) and each Engineer preference saved at its default (counts) |
| Work added to a launch (spec §6) | A launch that is not a first launch | ≤ 20 ms p95 from the launch restore returning to the decision not to show the welcome, on an on-disk store holding data; the store read runs off the main thread | In-suite benchmark on the CI runner, one warm-up then p95 over at least 20 iterations |
| Fits the smallest display (spec §6) | The welcome is laid out | The whole welcome visible without scrolling in 1280 × 800 points, less the menu bar | Test of the window's fitting size |
| Keyboard and VoiceOver (spec §6, AC-01) | The welcome is open | Every control reachable by Tab and announced with a label and value; Return starts, Escape skips | Test over the view's controls and key handling, plus a manual VoiceOver pass reported as unmeasured until run |

## 11. Risks and technical debt

| Risk / debt | Severity | Mitigation / owner |
|---|---|---|
| The test host cannot show that the welcome really takes focus over other apps on a real first launch, nor macOS's own permission and login prompts | Medium | Manual check on a clean macOS account (spec §7); reported as unmeasured until run — owner Andrii R, due: before the `v1.0.0` tag |
| VoiceOver's actual reading of the welcome is unverified in the suite | Medium | Labels and values asserted in tests; manual VoiceOver pass — owner Andrii R, due: before the `v1.0.0` tag |
| A first launch at login (after a reset whose login change macOS refused, then a quit with the welcome open) opens a window at login | Low | Accepted (spec §1); FocusBar cannot tell a login start from the Engineer opening it |
| Open at login chosen from a copy run off a disk image or the Downloads folder may not survive | Medium | Open question — spec §8, owner Andrii R, due: `specify` of release packaging |
| The `app-chrome-settings` 2 s reset budget is flaky on the public CI runner, so this slice's PR inherits red runs unrelated to it | Medium | Carried debt from part16 — owner decision (Andrii R), due: before the `v1.0.0` tag |
| Unsaved settings-window edits other than the four rhythm numbers stay staged in `SettingsController` when the welcome changes the preset | Low | Start rewrites only the four numbers (ADR-0003); the window saves the rest when it closes, as before |
| Opening and closing the settings window during the welcome saves the rhythm (commit-on-close writes even when unchanged), so a welcome left open at quit does not come back | Low | Accepted — spec AC-06 counts a value saved back to its default (ADR-0001, Negative) |

## 12. Glossary

See [CONTEXT](./CONTEXT.md) — first launch, welcome, welcome finished — and the glossaries it links.
