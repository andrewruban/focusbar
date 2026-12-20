---
status: Draft
owner: "Andrii R"
reviewers: ["Tech Lead", "Security Lead"]
updated_at: "2026-12-19"
feature_size: "M"
target_surfaces: [desktop-app]
---

# Software Architecture Document — app-chrome-settings

## 1. Introduction and goals

**Intent.** Add an "App" section to the existing settings window — open at login, show Dock icon,
menu-bar title format — and, set apart beneath it, "Reset local data…", which removes everything
FocusBar has stored and returns it to a first launch without a relaunch. Each setting applies at
once and shows what is really in effect; open at login shows the state macOS reports, including the
state in which macOS waits for the Engineer's approval. Reset asks first, with real counts, is
refused during a session in progress and in a launch whose stored data could not be opened, and is
all-or-nothing (spec §1, §2).

**Top-3 quality goals (1-liners; full scenarios in §10):**

1. **A reset that cannot destroy by accident or by halves** — nothing is removed without an explicit
   confirmation, nothing is removed underneath a session, and a reset either removes every stored
   kind or leaves everything as it was.
2. **Settings that tell the truth** — every setting shown is the one in effect; open at login is
   read from macOS each time the window is shown, never remembered.
3. **The timer's signals survive every presentation** — in every format overtime stays distinct
   without colour, assistive technology hears the same thing whatever the format, and the app can
   always be brought forward even when its menu-bar item cannot be seen.

**Stakeholders.**

| Role | Interest | Sign-off owner? |
|---|---|---|
| Engineer | Has FocusBar at login, in the Dock and as narrow in the menu bar as wanted; starts over cleanly on purpose | No |
| Tech Lead | SAD approval; keeps the frozen engine contract and the single path to the store intact | Yes |

**Who decided what.** The owner's standing instruction of 2026-12-17 is to take the recommended
option at every decision in this pipeline; the owner's only input to this feature is "go" on
2026-12-19, which chose Month 6 as the next work. Every decision in this document and its ADRs was
therefore taken by the document's author as the recommended option and has **not** been reviewed by
the owner. The ADRs name "the author, under the owner's standing instruction" as decider.

## 2. Constraints

**Technical.**
- Swift 6 language mode; macOS 14.0 minimum (`project.yml` `deploymentTarget`, `Package.swift`
  `.macOS(.v14)`); SwiftUI with AppKit where SwiftUI cannot reach; SwiftData for persistence. No
  third-party dependencies.
- `Packages/FocusCore` is frozen (`docs/features/timer-core/contracts/public-api.md`) and imports
  no storage framework. Returning to idle uses the engine's existing `cancel()`, reached through
  `SessionController.cancel()` — the same path as the Stop control.
- `Packages/FocusData` is the only place SwiftData appears outside the app target. The store is one
  `ModelContainer` shared by four actor adapters (`SessionStore`, `SettingsStore`,
  `SessionEnrichmentStore`, `WorklogStore`; `AppComposition.makeStores(from:)`), each opening its
  own `ModelContext` per call. The current schema, `SchemaV4`, holds seven stored kinds.
- All store access from the app goes through `SessionPersistenceCoordinator` (`CLAUDE.md`), which is
  `@MainActor`, counts write failures and knows whether the store is durable this launch
  (`markStoreNotDurable`).
- Two values already live outside the store, in the app's standard preferences domain: the
  note-prompt boundary pair (`NotePromptModel.swift`, `UserDefaults: NotePromptBoundaryStoring`).
- The app is a menu-bar agent twice over: `Info.plist` sets `LSUIElement`, and `AppDelegate.main()`
  sets `AppConfiguration.activationPolicy` (`.accessory`) before the run loop starts.
- App Sandbox is on (`FocusBar.entitlements`). The system's login-item service for the main app
  needs no entitlement; it does need the app to be installed where the system can find it, which a
  build run from Xcode's derived-data folder may not satisfy.
- The gate is `make vet && make test` — packages and the app bundle. The test host runs the app as
  an agent with no visible Dock and no real login item; it cannot show either.

**Organisational.**
- One owner working with coding agents; no second human reviewer. `ROADMAP.md` puts this in Month 6
  (`v1.0.0`); there is no hard deadline. Size M, route standard (`.size`, `.route`).

**Conventions.**
- `CLAUDE.md` — architecture boundaries and writing rules: cite by symbol, never by line number;
  never claim verified when only compiled; a comment explains why.
- Ports that the engine never consults are declared in `FocusData`, not `FocusCore`
  (`session-flow` ADR-0002), and have no default implementations, so a missing method is a compile
  error.
- A system service the app talks to sits behind an app-layer protocol with a production adapter and
  a test double (`Pasteboarding`, `session-flow` ADR-0003's notification seam).
- A dependency production always supplies is a required parameter, not a defaulted optional
  (`session-flow` review R7-F2).
- Tests use Swift Testing. Hosted-view tests that count AppKit controls broke on a macOS update
  (`HostedToggleBridging`); new UI is tested through its models.

**Regulatory / external.**
- No network and no telemetry (N4). No new entitlement.
- Security review: N/A, per spec §6.1 — no new authorization boundary; the destructive path is
  covered by AC-09 to AC-16.

## 3. Context and scope

FocusBar is a single-user, local-only menu-bar timer. This feature changes how the app presents
itself to macOS — whether macOS starts it at login, whether it appears in the Dock and the app
switcher, what its menu-bar item draws — and adds the one action that removes everything it has
stored. Three of these four touch state owned by macOS rather than by FocusBar, which is what makes
"show what is really in effect" (quality goal 2) a design problem rather than a binding.

<!-- brownfield: scanned 2026-12-19 at 98581a0. `docs/architecture-map.md` (reflects a2588bf,
     greenfield bootstrap) predates the code and was not used. Findings that shape this design:
     the agent presentation is fixed twice (Info.plist and `AppDelegate.main()`); the menu-bar title
     is a pure function of state (`TitleFormatter`) and the item's accessibility value is the bare
     time (`MenuBarController.syncTitle`); the store is one container shared by four actor adapters;
     the note-prompt boundary lives in the preferences domain, outside the store; the coordinator
     drains in-flight session-chain writes (`drainPendingOperations`) and, separately, enrichment
     writes (`drainEnrichmentWrites`, private, used only by `flushBeforeExit`); settings commits and
     enrichment writes are off the session chain; restore and wake realignment apply state through
     `reconcile`, not through commands, and write outside the observer; durability is the private
     `isStoreDurable` and restore completion the private `hasCompletedRestore`; `SettingsFormModel`
     holds its own field text, re-synced only when a reused window is shown;
     `SettingsWindowController.show()` has an `onWillShow` hook and reuses one window; Stop is
     offered in every running state (`SessionAction.validActions(for:)`). -->

**External systems (in / out):**

| Actor or system | Type | Interaction |
|---|---|---|
| Engineer | Person | Changes the three settings, asks for a reset and confirms or cancels it, approves the login item in System Settings |
| macOS login-item service | System (external) | Registers and unregisters FocusBar to open at login; reports its state (on, waiting for approval, off, not found); opens the Login Items pane of System Settings |
| macOS Dock and app switcher | System (external) | Show FocusBar when its presentation is regular; deliver a reopen when its Dock icon is clicked or it is opened again from Finder |
| macOS menu bar | System (external) | Draws the status item; may hide it behind the notch or other items |
| Assistive technology (VoiceOver) | System (external) | Announces the status item's label and value |
| System Settings | System (external) | Where the Engineer approves or removes the login item, outside FocusBar |

**C4 Context (L1):**

```mermaid
C4Context
    title app-chrome-settings — System Context

    Person(engineer, "Engineer", "Chooses how FocusBar presents itself - resets its local data")

    System(focusbar, "FocusBar", "macOS menu-bar focus timer — this feature adds the App settings and Reset local data")
    System_Ext(loginitems, "macOS login-item service", "Opens FocusBar at login - reports registration and approval state")
    System_Ext(dock, "macOS Dock and app switcher", "Shows FocusBar when its presentation is regular - delivers reopen")
    System_Ext(menubar, "macOS menu bar", "Draws the status item - may hide it")
    System_Ext(ax, "Assistive technology", "Announces the status item")
    System_Ext(settings, "System Settings", "Where the login item is approved or removed")

    Rel(engineer, focusbar, "Changes settings, confirms a reset", "local UI")
    Rel(focusbar, loginitems, "Registers, unregisters, reads state", "ServiceManagement")
    Rel(focusbar, dock, "Switches presentation", "AppKit")
    Rel(dock, focusbar, "Reopen on Dock click or re-open", "AppKit")
    Rel(focusbar, menubar, "Draws the title in the chosen format", "AppKit")
    Rel(ax, focusbar, "Reads label and value", "Accessibility")
    Rel(engineer, settings, "Approves or removes the login item")
    Rel(settings, loginitems, "Changes approval")
```

## 4. Solution strategy

**Target surface.** `desktop-app` only — the existing menu-bar app; no new runnable unit.
**UI architecture:** a new SwiftUI section inside the existing settings window, backed by an
`@Observable` main-actor model, and the system's own alert for the reset confirmation — as every
earlier settings feature did (`settings-presets` ADR-0003). Neither choice had a live alternative,
so neither is an ADR.

**Top strategic choices (the seeds for ADRs):**

1. **The two presentation preferences live in the preferences domain, not the store.** The Dock
   presentation has to be chosen in `AppDelegate.main()`, before the run loop and long before the
   store opens (an open may take up to ten seconds, `AppComposition.storeOpenTimeout`); the menu-bar
   title is drawn the moment `makeMenuBar` builds the item; and both must keep working in a launch
   whose store could not be opened. A synchronous, always-available preference satisfies all
   three; a store row satisfies none without a second, pre-store copy. → ADR-0001.
2. **A reset removes every stored kind in one store transaction, through a port of its own, and
   only the coordinator calls it.** One `ModelContext` deletes every model of the current schema and
   saves once, so the store is all-or-nothing on its own (quality goal 1). The list of kinds comes
   from the schema itself, so a kind added later is covered — or fails the completeness test — by
   construction. → ADR-0002.
3. **The reset is a fixed sequence with a latch.** Refusals are judged at the moment of confirming;
   from then until the end no session can start; the store goes first, then the preferences, then
   the login item — so a store failure leaves everything as it was, and macOS refusing the last step
   cannot undo the first. → ADR-0003.
4. **The first-launch state is re-seeded in place.** After the store is empty each live owner of
   state resets itself — reusing the reloads that already run at launch — rather than the launch
   wiring being run again to build replacements. The spec already rules out a relaunch (AC-09).
   → ADR-0004.

Two further choices are made where they apply: open at login is read from macOS through an
app-layer port on every showing of the window and never cached (§5, ADR-0005), and the Dock icon is
a runtime switch of the presentation, with the bundle kept a menu-bar agent (§8, ADR-0006).

Each tactical decision in later sections traces to one of these seeds. Tactical decisions that
contradict a strategic choice are red flags and belong in §11.

## 5. Building block view

The app keeps its existing shape — a thin SwiftUI and AppKit surface over ports, with the engine and
the storage adapter in their own packages. This feature adds one adapter to `FocusData` (the reset
port), two app-layer protocols over macOS (the login item and the presentation), and one folder of
app-layer types. The title format is a parameter of the existing pure formatter, so the format ×
state matrix of spec §6's accessibility row is proven without hosting a view.

**Internal decomposition:**

```
Packages/FocusData/Sources/FocusData/
├── LocalDataResetting.swift      LocalDataCounts, the LocalDataResetting port (ADR-0002)
└── LocalDataStore.swift          actor over the shared ModelContainer; deletes every kind of the
                                  current schema in one ModelContext and saves once

App/FocusBar/
├── AppChrome/
│   ├── AppChromePreferences.swift   MenuBarTitleFormat; AppChromePreferenceStoring protocol + the
│   │                                UserDefaults adapter; the key list a reset clears (ADR-0001)
│   ├── LoginItemControlling.swift   LoginItemState (on, approvalNeeded, off); protocol + the
│   │                                system adapter over the main app's login-item service (ADR-0005)
│   ├── AppPresentation.swift        PresentationApplying protocol + the NSApplication adapter;
│   │                                the reopen / switch-in rule (ADR-0006)
│   ├── AppChromeSettingsModel.swift @MainActor @Observable: format, Dock icon, login-item state and
│   │                                its last message; refreshLoginItem() on every showing
│   ├── LocalDataReset.swift         @MainActor: the reset sequence of ADR-0003 — refusals, counts,
│   │                                latch, order, re-seed list (ADR-0004), outcome
│   └── AppChromeSectionView.swift   the App section and the separated "Reset local data…" button;
│                                    the confirmation and outcome alerts
├── MenuBar/TitleFormatter.swift     + MenuBarTitleFormat parameter; + the format-independent
│                                    accessibility value naming the phase (spec AC-08)
├── MenuBar/MenuBarController.swift  + the title format to draw with; re-syncs when it changes
├── Session/SessionController.swift  + the start latch: start, startNext and their notification
│                                    routes are refused while it is held (ADR-0003)
├── Session/SessionPersistenceCoordinator.swift
│                                    + canReachStoredData and hasFinishedLaunchRestore (read-only
│                                      views of isStoreDurable and hasCompletedRestore);
│                                      localDataCounts(); removeAllLocalData(); while the latch is
│                                      held: state-change writes suppressed, enrichment and settings
│                                      writes held in arrival order, wake realignment deferred;
│                                      resetToFirstLaunch(). The reset port is a required dependency
│                                      at AppComposition.makePersistence
├── Settings/                        + resetToFirstLaunch() on SettingsController, the sound and
│                                      worklog models; SettingsFormModel.resyncFromController() is on
│                                      the re-seed list (AC-15); SettingsView hosts the App section
├── Popover/NotePromptModel.swift    + resetToFirstLaunch(): clears the boundary pair and the
│                                      per-instance establishment memo, then establishes the boundary
│                                      against the empty history exactly as a first launch does
├── Popover/FocusPickerView.swift    FocusPickerModel's recent-task names reload on the store
│                                      revision the reset bumps
├── Today/TodayModel.swift           unchanged: reloads on the store revision the reset bumps
└── FocusBarApp.swift                main(): presentation from the stored preference; composition of
                                     the new types; reopen and activation hooks on AppDelegate
```

**Responsibilities and rules.**

- `LocalDataStore` is the only type that deletes stored rows of more than one kind. Its kind list is
  `SessionSchemaMigrationPlan`'s current schema's `models`, never a hand-written list (ADR-0002).
- `LocalDataReset` owns the order and nothing else: it asks the coordinator, the controller, the
  preferences and the login item to do their parts, in the order of ADR-0003, and turns the result
  into one of five outcomes — refused (session in progress), refused (stored data not reachable),
  failed (nothing changed), done, done but open at login still on.
- `AppChromeSettingsModel` never caches the login-item state across showings. It holds the last
  state read and the last failure message; both are replaced on every refresh (ADR-0005).
- `TitleFormatter` stays pure. The accessibility value is a separate function of state alone, so it
  cannot depend on the format by construction (spec AC-08).
- The coordinator remains the only path to the store; `LocalDataReset` holds no store.

**C4 Container (L2):**

```mermaid
C4Container
    title app-chrome-settings — Containers

    Person(engineer, "Engineer")

    Container_Boundary(app, "FocusBar") {
        Container(ui, "Settings window and menu-bar item", "SwiftUI + AppKit", "App section, reset confirmation, title in the chosen format")
        Container(chrome, "App-chrome layer", "Swift, main actor", "Preferences, login-item and presentation adapters, the reset sequence")
        Container(core, "Session layer", "Swift, main actor", "SessionController with the start latch - SessionPersistenceCoordinator")
        ContainerDb(store, "Session store", "SwiftData", "Seven stored kinds - LocalDataStore removes all in one save")
        ContainerDb(prefs, "Preferences domain", "UserDefaults", "Dock icon, title format, note-prompt boundary")
    }

    System_Ext(loginitems, "macOS login-item service", "Registration and approval state")
    System_Ext(dock, "macOS Dock and app switcher", "Presentation and reopen")

    Rel(engineer, ui, "Chooses, confirms", "local UI")
    Rel(ui, chrome, "Settings changes, reset request")
    Rel(chrome, core, "Latch, counts, removal, re-seed")
    Rel(core, store, "Reads and writes", "SwiftData")
    Rel(chrome, prefs, "Reads and writes", "UserDefaults")
    Rel(chrome, loginitems, "Registers, unregisters, reads", "ServiceManagement")
    Rel(chrome, dock, "Switches presentation", "AppKit")
    Rel(dock, chrome, "Reopen", "AppKit")
```

## 6. Runtime view

**Critical flow 1: the Engineer resets local data from idle**

```mermaid
sequenceDiagram
    actor Engineer
    participant UI as Settings window
    participant Reset as LocalDataReset
    participant Session as SessionController
    participant Coord as SessionPersistenceCoordinator
    participant Store as LocalDataStore
    participant Prefs as Preferences domain
    participant Login as Login-item service

    Engineer->>UI: chooses Reset local data
    UI->>Reset: request
    Reset->>Session: is a session in progress?
    Reset->>Coord: can it reach stored data, and has the launch restore finished?
    Reset->>Coord: counts of sessions, notes, task names
    Coord->>Store: count each kind
    Reset-->>UI: confirmation with counts, cancel by default
    Engineer->>UI: confirms
    UI->>Reset: confirmed
    Reset->>Session: in progress now? no — hold the start latch
    Reset->>Coord: suppress state-change writes, hold new enrichment and settings writes, defer wake realignment
    Reset->>Coord: drain the session chain and in-flight enrichment writes
    Reset->>Coord: remove all local data
    Coord->>Store: delete every kind, save once
    alt the save fails
        Store-->>Coord: error
        Coord-->>Reset: failed
        Reset->>Coord: replay the held writes, run any deferred realignment
        Reset->>Session: release the latch
        Reset-->>UI: reset did not happen, data unchanged
    else the save succeeds
        Store-->>Coord: ok
        Reset->>Prefs: clear FocusBar's preferences
        Reset->>Coord: discard the held writes
        Reset->>Coord: re-seed every live model to first launch
        Reset->>Session: cancel to idle, write suppressed
        Reset->>Session: release the latch
        Reset->>Login: turn open at login off
        alt macOS refuses
            Login-->>Reset: error
            Reset-->>UI: reset done, open at login still on, where to change it
        else
            Reset-->>UI: reset done
        end
    end
```

**Critical flow 2: the settings window is shown while open at login waits for approval**

```mermaid
sequenceDiagram
    actor Engineer
    participant UI as Settings window
    participant Model as AppChromeSettingsModel
    participant Login as Login-item service
    participant SysSettings as System Settings

    Engineer->>UI: opens the window or returns to it
    UI->>Model: refresh the login item
    Model->>Login: read the state
    Login-->>Model: waiting for approval
    Model-->>UI: approval needed, with the action
    Engineer->>UI: chooses Open System Settings
    UI->>Model: open the Login Items pane
    Model->>SysSettings: open
    Engineer->>SysSettings: approves FocusBar
    Engineer->>UI: returns to FocusBar
    UI->>Model: refresh the login item
    Model->>Login: read the state
    Login-->>Model: on
    Model-->>UI: on
```

### Flows added by `sequences`

The two seed flows above stand as written. The flows below use the generic runtime vocabulary and
cover the remaining acceptance criteria. How the generic participants map onto §5:

| Participant | §5 building blocks |
|---|---|
| `user` | the Engineer |
| `ui` | the settings window's App section and its alerts; the menu-bar item in the format flow |
| `service` | `AppChromeSettingsModel`, `LocalDataReset`, `SessionController` and `SessionPersistenceCoordinator` — everything on the main actor between the view and the stores |
| `data-store` | `LocalDataStore` and the store behind it, and the preferences domain |
| `external-system` | the macOS login-item service, the Dock and app switcher, assistive technology |

All flows are synchronous in the sense of this stage: nothing is queued or delivered later, and the
one external call that can be refused (the login-item service) is answered at once and never
retried by FocusBar. No flow needs an idempotency key, a retry or a dead-letter branch.

### Open at login is turned on or off

Covers AC-01 and AC-03. Seed flow 2 covers the approval-needed state (AC-02) and a change made in
System Settings (AC-04).

```mermaid
sequenceDiagram
    autonumber
    actor U as user
    participant UI as ui
    participant S as service
    participant X as external-system

    Note over U,X: Precondition: the settings window is showing the state macOS reported on this showing
    U->>UI: turns open at login on, or off
    UI->>S: change open at login
    S->>X: register, or unregister, FocusBar's main app
    alt macOS accepts the change
        X-->>S: done
        S->>X: read the state
        X-->>S: on, approval needed or off
        S-->>UI: the state macOS reports
        UI-->>U: the setting shows that state - approval needed carries its explanation and action
    else macOS refuses the change
        X-->>S: refused
        S->>X: read the state
        X-->>S: the state macOS still holds
        S-->>UI: that state, with the refusal
        UI-->>U: the setting shows macOS's state and says macOS did not accept the change - nothing else changed
    end
    Note over U,X: Postcondition: nothing about open at login is stored by FocusBar - a relaunch reads macOS again
```

### A reset is refused or cancelled before anything is removed

Covers AC-10, AC-11 and AC-14, and the design's refusal while the launch restore is unfinished
(ADR-0003).

```mermaid
sequenceDiagram
    autonumber
    actor U as user
    participant UI as ui
    participant S as service
    participant D as data-store

    U->>UI: chooses Reset local data
    UI->>S: reset requested
    alt a focus, overtime, break or paused segment is running
        S-->>UI: refused, session in progress
        UI-->>U: local data cannot be reset while a session is in progress - stop the session first
    else the stored data could not be opened this launch
        S-->>UI: refused, stored data not reachable
        UI-->>U: FocusBar cannot reach its stored data in this launch, so it cannot remove it - quitting and opening FocusBar again may let it
    else the launch restore has not finished
        S-->>UI: refused, still opening the stored data
        UI-->>U: FocusBar is still opening its stored data - try again in a moment
    else idle or resting between segments
        S->>D: count sessions, notes and recent task names
        D-->>S: three counts
        S-->>UI: confirmation with the counts
        UI-->>U: what will be removed, each count shown even at zero, cannot be undone - cancel is the default
        U->>UI: cancels, presses Return, or closes the confirmation
        UI->>S: not confirmed
        Note over S,D: nothing is removed and no setting changes
    end
```

### A session starts while the confirmation is open

Covers AC-12. The confirmed-and-idle path continues as seed flow 1.

```mermaid
sequenceDiagram
    autonumber
    actor U as user
    participant UI as ui
    participant S as service
    participant D as data-store

    Note over U,D: Precondition: the confirmation is open - the Engineer was resting between segments
    S->>S: a focus starts - automatic start, a notification action or the popover
    opt the focus completes and is recorded before the Engineer confirms
        S->>D: record the completed session
        Note over S,D: the session is now resting or idle again
    end
    U->>UI: confirms
    UI->>S: confirmed
    S->>S: is a session in progress at this moment?
    alt yes
        S-->>UI: refused, session in progress
        UI-->>U: the same explanation as before the confirmation - nothing is removed
    else no
        S->>S: hold the start latch - every command that starts a segment is refused until the reset ends
        Note over S,D: continues as seed flow 1 - the session recorded meanwhile is removed with everything else
    end
```

### The settings window is open with unsaved rhythm edits when the reset happens

Covers AC-15.

```mermaid
sequenceDiagram
    autonumber
    actor U as user
    participant UI as ui
    participant S as service
    participant D as data-store

    Note over U,D: Precondition: the Engineer typed rhythm values in the open settings window and has not closed it
    U->>UI: resets local data and confirms
    UI->>S: confirmed
    S->>D: remove all local data, as in seed flow 1
    D-->>S: removed
    S->>S: re-seed - the staged rhythm and the field text become the default preset's
    S-->>UI: first-launch values
    UI-->>U: the window shows the default preset's rhythm at once
    opt the Engineer edits again in the same window
        U->>UI: types a new value
    end
    U->>UI: closes the window
    UI->>S: commit what is staged
    S->>D: save the rhythm - the default, or the edit made after the reset
    Note over U,D: Postcondition: no value typed before the reset is ever saved
```

### The Dock icon is shown, used and started with

Covers AC-05, AC-06, AC-06b and AC-17.

```mermaid
sequenceDiagram
    autonumber
    actor U as user
    participant UI as ui
    participant S as service
    participant D as data-store
    participant X as external-system

    alt the Engineer changes the setting
        U->>UI: turns the Dock icon on, or off
        UI->>S: change the Dock icon
        S->>D: remember the choice
        S->>X: switch the presentation
        X-->>U: FocusBar appears in, or leaves, the Dock and the app switcher
        S->>UI: keep the settings window in front
        Note over S,X: a running session carries on - nothing in the timer is touched
    else the Engineer clicks the Dock icon, or opens FocusBar again from Finder, Launchpad or Spotlight
        X->>S: reopen
        S->>UI: show the settings window
        UI-->>U: the settings window opens, or comes to the front
    else the Engineer switches to FocusBar with the app switcher
        X->>S: FocusBar became active
        alt no FocusBar window is visible, launch has finished, the activation did not come from a click on the menu-bar item, and it is not the activation of FocusBar's own start
            S->>UI: show the settings window
            UI-->>U: the settings window opens
        else otherwise
            Note over S,UI: nothing opens - a click on the menu-bar item shows the popover as usual
        end
    else FocusBar starts, at login or opened while not running
        S->>D: read the Dock choice before the run loop
        S->>X: apply the presentation without activating
        X-->>U: a Dock icon if the choice is on - no window opens, focus stays where it was
        Note over S,X: an activation within 2 s of the launch finishing is the start's own and opens nothing
    end
```

### The menu-bar format is chosen

Covers AC-07 and AC-08.

```mermaid
sequenceDiagram
    autonumber
    actor U as user
    participant UI as ui
    participant S as service
    participant D as data-store
    participant X as external-system

    U->>UI: chooses icon and time, time only, or icon only
    UI-->>U: time only is described as hiding which phase is running - icon only as hiding the time
    UI->>S: change the format
    S->>D: remember the format
    S->>UI: redraw the menu-bar item in the new format
    UI-->>U: within one second - the item in the chosen format, in whatever state the timer is
    alt the timer is in overtime
        UI-->>U: a signed time, or the overtime symbol in icon only - never colour alone
    end
    X->>UI: reads the item for assistive technology
    UI-->>X: a fixed label, and a value naming the phase and the time, the same in every format
    Note over U,X: Postcondition: the timer is untouched - the format holds after a relaunch
```

### Coverage

| User story | Flows |
|---|---|
| US-01 | open at login turned on or off · seed flow 2 |
| US-02 | the Dock icon is shown, used and started with |
| US-03 | the menu-bar format is chosen |
| US-04 | seed flow 1 · refused or cancelled · a session starts meanwhile · unsaved rhythm edits |
| US-05 | the Dock icon flow, the reopen and switch-in branches |

| AC | Shown by |
|---|---|
| AC-01 | open at login, the accepted branch |
| AC-02 | seed flow 2 |
| AC-03 | open at login, the refused branch |
| AC-04 | seed flow 2 (the window is shown again and reads macOS) |
| AC-05 | the Dock icon flow, the change branch |
| AC-06 | the Dock icon flow, the reopen and switch-in branches |
| AC-06b | the Dock icon flow, the start branch |
| AC-07 | the format flow |
| AC-08 | the format flow, the overtime `alt` and the assistive-technology steps |
| AC-09 | seed flow 1, the success branch (counts and confirmation in its opening steps) |
| AC-10 | refused or cancelled, the last branch |
| AC-11 | refused or cancelled, the first branch; a session starts meanwhile, the refusal branch |
| AC-12 | a session starts meanwhile |
| AC-13 | seed flow 1, the failure branch |
| AC-14 | refused or cancelled, the second branch |
| AC-15 | unsaved rhythm edits |
| AC-16 | seed flow 1, the macOS-refuses branch |
| AC-17 | the Dock icon flow, the reopen branch |

**Flagged for later stages — nothing here is decided by this section.**

- For `data-model`: the only new reads are three counts; the only new write is a deletion of every
  stored kind. No entity, column or index is added; the two new preferences are outside the store
  (ADR-0001). A `data-model` pass would document the touched kinds and stage no migration.
- For `api`: no endpoint or event exists in this app; the new ports (`LocalDataResetting`,
  `LoginItemControlling`, `PresentationApplying`, `AppChromePreferenceStoring`) are in-process
  Swift protocols, listed in §5.
- The refusal while the launch restore is unfinished has no acceptance criterion of its own; its
  text is the design's (ADR-0003). No participant was added beyond §5.

## 7. Deployment view

<!-- N/A: the feature ships inside the existing app bundle — no new process, service, entitlement
     or schema stage. -->

Two deployment-relevant facts. The login-item service registers the app at the path it is run
from: a build run from Xcode's derived-data folder registers that copy, and a copy moved later is
reported as off until registered again (§11). And no schema stage is added, so a downgrade to
`v0.5.1` opens the store unchanged; it ignores the two new preferences.

## 8. Crosscutting concepts

| Concept | Convention | Where defined |
|---|---|---|
| Store access | Every store read and write, including the counts and the removal, goes through `SessionPersistenceCoordinator`. The two presentation preferences are deliberately not in the store | `CLAUDE.md`; ADR-0001, ADR-0002 |
| System state | State owned by macOS (open at login) is read on every showing and never cached; a failed change shows the state macOS reports plus a plain-language message | ADR-0005 |
| Destructive action | One action, confirmed by the system alert with cancel as the default and Return bound to cancel, Escape cancelling through a key monitor while it is up; a quit during a reset waits for it to end; refusals judged at confirmation; fixed order; latch released on every exit path | ADR-0003 |
| Presentation | The bundle stays an agent; the presentation is switched at runtime from the stored preference, before the run loop at launch and on every change | ADR-0006 |
| Concurrency | Models, the reset sequence and the coordinator are main-actor; stores are actors. The refusal check and taking the latch happen in one main-actor turn, before the first `await` | Swift 6 strict concurrency; ADR-0003 |
| Failure handling | A store failure during reset changes nothing and says so; no `fatalError` on a recoverable path | ADR-0003 |
| Accessibility | The status item's accessibility label is fixed and its value names the phase and the time, independent of the format; the reset alert and section use standard controls | spec AC-08; here |
| Privacy | Nothing is logged by this feature; the counts shown in the confirmation are numbers only, never task names | spec §6.1; here |
| Internationalisation | Interface strings are English, as in the rest of the app | here |
| Testing | Pure formatter and accessibility value over the state × format matrix; the reset sequence against a coordinator over doubles, plus an on-disk `LocalDataStore` for completeness, atomicity and duration; doubles for the login-item service and the presentation. No new test counts AppKit controls in a hosted tree | SAD §2 Conventions |

## 9. Architecture decisions

| # | Title | Status | Section |
|---|---|---|---|
| 0001 | Keep the Dock-icon and menu-bar-format preferences in the app's preferences domain, not the store | Accepted | §4 |
| 0002 | Remove every stored kind in one transaction through a LocalDataResetting port that only the coordinator calls | Accepted | §4 |
| 0003 | Reset in a fixed order — store, preferences, login item — behind a session-start latch held from confirmation to completion | Accepted | §4 |
| 0004 | Re-seed the first-launch state in place by resetting each live model, not by rebuilding the launch wiring | Accepted | §4 |
| 0005 | Read open at login from the system on every showing of the settings window, through a LoginItemControlling port | Accepted | §5 |
| 0006 | Switch the Dock presentation at runtime from the stored preference and keep the bundle a menu-bar agent | Accepted | §8 |

ADR files live under `docs/features/app-chrome-settings/adr/NNNN-<title>.md`.

Decided inline, below the ADR gate: the target surface and UI architecture (§4 — no live
alternative); the title format as a parameter of the pure `TitleFormatter` and the accessibility
value as a separate function of state alone (§5 — reversible, one module); the system alert as
the reset confirmation, with cancel as the default button (§8 — spec AC-09 fixes the behaviour);
the counts shown as numbers only (§8, privacy).

## 10. Quality requirements

Numbers are quoted from spec §6 without change.

**QG-1. A reset that cannot destroy by accident or by halves**
- **When:** a reset is asked for from idle, from rest, during each kind of session in progress, in a
  launch whose stored data is not reachable, with a session starting while the confirmation is open,
  and with a store that fails the write; the store holds at least one record of every kind.
- **Then:** refusals before confirmation for a session in progress and for unreachable data; a
  refusal at confirmation when a session is then in progress; no session can start from
  confirmation to completion; "0 records removed and 0 preferences changed — inside or outside the
  store — when the removal fails partway"; after a successful reset "0 records of any stored kind,
  and 0 of the preferences FocusBar itself defines … left after a reset, while what macOS remembers
  for the app on its own is untouched" — "left" meaning carried over from before the reset: the
  re-seed writes the same note-prompt boundary a first launch writes, and the test compares the
  preferences with a fresh install after its first launch; the reset completes in "≤ 2 s p95 on an on-disk store of
  10 000 sessions, 10 000 notes and 500 recent task names".
- **How verify:** `LocalDataReset` tests over a coordinator with a store double that fails on
  demand and a controller driven into each state, including a note save and a task-name retry
  issued while the latch is held, a reset requested before the launch restore finishes, and a
  settings window closed after a reset (AC-15); an on-disk `LocalDataStore` test that seeds every
  kind of the current schema's `models` and asserts none is left; an on-disk atomicity test that
  makes the store's save fail after the deletions are staged (the store file made read-only) and
  asserts every row and every preference is still there — reported as unmeasured if the platform
  cannot be made to fail that way; the duration benchmark inside
  the gate's suite on the CI runner, one warm-up then p95 over at least 20 iterations (spec §6
  measurement note).

**QG-2. Settings that tell the truth**
- **When:** the login-item double reports each state it can, before and after each change, and
  refuses register and unregister; the window is opened, brought forward and returned to.
- **Then:** "0 mismatches over every state the system can report, on every showing of the window";
  the Dock switch is applied "before control returns from the choice, 0 failures"; a format choice
  is visible in the menu bar "≤ 1 s from the choice".
- **How verify:** `AppChromeSettingsModel` tests with the login-item double and a presentation
  double; an in-suite test reading the app's presentation mode on the CI runner; a menu-bar test with
  an injected clock checking the title the item is given. The Dock icon appearing within one second
  is a manual check in the running app, reported as unmeasured until run.

**QG-3. The timer's signals survive every presentation**
- **When:** every timer state is drawn in each of the three formats; the app is reopened and
  switched to with no window open; the popover is opened.
- **Then:** overtime is distinct without colour in every format; "identical announced label and
  value across the three formats for every timer state"; reopen and switch-in bring the settings
  window forward, a click on the menu-bar item does not; opening the popover makes "0 additional
  reads of stored data and 0 system login-service queries".
- **How verify:** a unit test over the state × format matrix of `TitleFormatter` and the
  accessibility value; `AppPresentation` rule tests with the activation sources as inputs; counting
  doubles around the popover-open path.

## 11. Risks and technical debt

| Risk / debt | Severity | Mitigation | Owner |
|---|---|---|---|
| The reset removes months of history; a defect in its sequence is the one bug in the product that destroys data | High | Confirmation with counts and cancel as default (AC-09); store-first order (ADR-0003); the failure path and the session-race path each have a test; spec §3 promises no undo, so the review pass must read the sequence line by line | Tech Lead |
| A write that is off the session chain — a note, a task-name retry, a settings commit, the mute or worklog preference — lands after the deletion and leaves a record behind | High | Held in arrival order while the latch is held: discarded on success, replayed on failure (ADR-0003); in-flight enrichment writes drained first; a test issues each kind during a reset | Tech Lead |
| The launch restore or a wake realignment puts a running session back after the deletion | High | The reset is not offered until the launch restore has finished (the same explanation as AC-14, naming that FocusBar is still opening its data); wake realignment is deferred while the latch is held and run after it | Tech Lead |
| The latch is not released on some exit path and the timer can never start again until relaunch | Medium | Released by `defer` in the one function that takes it; a test throws from every step and asserts a start succeeds afterwards | Tech Lead |
| With the Dock icon shown, the switch-in rule misreads a menu-bar click as a switch-in and opens the settings window on every popover open | Medium | The menu-bar controller marks its own click before the popover shows; a test drives both sources. The real activation order is a manual check in the running app | Tech Lead |
| A reopen in the first instants of a launch, before launch wiring has built the settings window, is ignored | Low | The window is built after the settings load, which is bounded by `storeOpenTimeout`; a second reopen works. Named in the user guide | Andrii R |
| A build run from Xcode's derived-data folder, or a copy later moved, registers or loses the login item at that path; the Engineer sees off where they expected on | Medium | The window shows macOS's state (ADR-0005), never the remembered wish. The user guide says to run FocusBar from Applications. The real login is a manual check | Andrii R |
| AC-06b — a start with the Dock icon on does not take focus — depends on how macOS activates a regular app launched at login; the test host cannot observe it | Medium | `main()` applies the policy without calling activate; a became-active within `AppComposition.launchActivationWindow` (2 s) of `applicationDidFinishLaunching` returning is taken as the start's own and opens no window (review 2026-12-19, finding 3). Manual check at a real login and a Finder launch, reported as unverified until run | Andrii R |
| `LocalDataStore` deletes kinds owned by four other adapters; a future adapter that keeps derived state outside the store (a cache) would survive a reset | Low | ADR-0004's re-seed list plus the observable first-launch assertions; the completeness test covers the store only | Tech Lead |
| The spec's KPIs rest on a 14-day dogfood window; the windows for `v0.4.0` and `v0.5.0` were never run | Medium | Reported as "not run" in the part report unless it happens (spec §7) | Andrii R |
| Spec §8: does a reset bring first-run onboarding back? | Open question | Default: yes, as part of the first-launch state. Resolve in `specify` of `first-run-onboarding`, which must also add its flag to ADR-0004's re-seed list and to the preferences key list | Andrii R |
| Spec §8: should a minutes-only format be offered? | Open question | Default: no. Resolve in `specify` of Month 7 (`v1.1.0`); `MenuBarTitleFormat` is an enum, so adding a case is local | Andrii R |
| Spec §8: which login setting does onboarding write? | Open question | Default: the same one, through `LoginItemControlling`, so AC-04 holds whichever surface changed it. Resolve in `specify` of `first-run-onboarding` | Andrii R |

**Accepted debt (acceptable in `v1.0.0`, plan to fix later):**
- The two presentation preferences are not counted by the coordinator's write-failure counters
  (ADR-0001); writes to the preferences domain report no failure to count.
- Deleted rows remain in the database file's free pages until reused (spec §3, no secure erasure).
- `docs/architecture-map.md` is still the greenfield bootstrap map; re-running `survey` is the fix,
  as `today-worklog` already noted.

## 12. Glossary

Domain terms are canonical in [`CONTEXT.md`](./CONTEXT.md); they are repeated here only where this
document leans on them. The last four rows are technical terms introduced by this design.

| Term | Meaning |
|---|---|
| Engineer | The single local user of FocusBar |
| App-chrome settings | Open at login, Dock icon and menu-bar title format |
| Approval needed | Open at login asked for but waiting for the Engineer's approval in System Settings |
| Local data | Everything FocusBar stores on this Mac — store and preferences; not open at login, which macOS holds |
| Session in progress | A focus, overtime, break or paused segment; not rest and not idle |
| Stored data not reachable this launch | The store could not be opened; FocusBar runs on this launch's data only |
| Start latch | The flag held from confirming a reset to its end, during which every command that starts a segment is refused |
| Presentation | Whether FocusBar runs as a menu-bar agent or as a regular app with a Dock icon |
| Re-seed | Reloading a live model from the emptied store and preferences, as at launch |
| Switch-in | The app becoming active by the app switcher, as opposed to a reopen or a click on its own menu-bar item |
