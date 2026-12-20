---
status: Draft
owner: "Andrii R"
reviewers: ["Tech Lead", "Security Lead"]
updated_at: "2026-12-20"
feature_size: "M"
target_surfaces: [desktop-app]
---

# Software Architecture Document — global-hotkeys

## 1. Introduction and goals

**Intent.** Give FocusBar two fixed global shortcuts — start/pause (Control-Option-Command with the
US-P key) and finish (the same with the US-F key) — that work while another app is active, on by
default and switched off together in the settings window (spec §1, §2). A shortcut only ever issues
a command the popover offers in the current state; finish takes a second press in the same segment;
every press FocusBar receives shows a brief confirmation that does not take focus and is announced
to assistive technology. FocusBar asks for no permission and never receives any key press but its
own two combinations.

**Top-3 quality goals (1-liners; full scenarios in §10):**

1. **Private and permission-free by construction** — FocusBar receives only its two combinations,
   requests no permission, and holds neither combination once the switch is off or the app has
   quit.
2. **No press leaves the timer in a state the Engineer did not choose** — a shortcut does only what
   the popover offers, finish cannot happen from one press, a held key or a press that lands in a
   different segment, and presses never race the launch restore or the wake realignment.
3. **Every received press is answered at once** — the new state, the pending second press or the
   reason for a refusal is on screen within the press budget and announced to assistive technology,
   whatever the menu-bar format and over full-screen apps.

**Stakeholders.**

| Role | Interest | Sign-off owner? |
|---|---|---|
| Engineer | Drives the timer from the keyboard without leaving the current app, and trusts the shortcuts with privacy and other apps' combinations | No |
| Tech Lead | SAD approval; keeps the frozen engine contract, the single path to the store and the notification-permission rule intact | Yes |

**Who decided what.** The owner's standing instruction of 2026-12-17 is to take the recommended
option at every decision in this pipeline; the owner's only input to this feature is "делай
global-hotkeys" on 2026-12-20. Every decision in this document and its ADRs was taken by the
document's author as the recommended option and has **not** been reviewed by the owner. The ADRs
name "the author, under the owner's standing instruction" as decider.

## 2. Constraints

**Technical.**
- Swift 6 language mode; macOS 14.0 minimum (`project.yml` `deploymentTarget`); SwiftUI with AppKit
  where SwiftUI cannot reach. No third-party dependencies (`CLAUDE.md`), so no shortcut library;
  Apple's own frameworks only.
- App Sandbox is on (`FocusBar.entitlements` holds only `com.apple.security.app-sandbox`). No new
  entitlement. Spec AC-08 rules out any facility that observes other apps' key presses — a global
  key-event monitor or an event tap — because each needs an Accessibility or Input Monitoring grant
  and would receive every key press. `focusbar_v1_plan.md` §9's "monitored-events approach" is kept
  for its constraint only (spec §1).
- `Packages/FocusCore` is frozen (`docs/features/timer-core/contracts/public-api.md`). Every
  shortcut command reaches the engine through an existing `SessionController` command — `start`,
  `pause`, `resume`, `startNext`, `endEarly`, `finishOvertime` — so the session-start latch
  (`takeStartLatch`) and every guard those commands carry apply unchanged.
- All engine access is on the main actor through `SessionController`; all store access through
  `SessionPersistenceCoordinator`. This feature writes nothing to the store.
- `SessionController.StateChangeOrigin` has two cases today, `.command` and `.timer`. It is read by
  `NotificationManager.observationPlan(for:origin:)` (a focus reached by `.command` requests
  notification permission), by `SoundPlayer.soundToPlay(for:origin:)` (only `.timer` plays) and by
  the coordinator (`.command` bumps `userCommandGeneration`, which arbitrates restore races).
- The launch restore runs in `AppComposition.makeLaunchRestoreTask`. `AppComposition.terminate`
  awaits, in sequence and each under its own bound, the restore, the end of a reset in progress, the
  settings window's close-commit, and then the exit flush (`terminateFlushTimeout`'s doc: the bounds
  are sequential, not shared). Releasing the combinations is added to that path. The wake realignment
  (`SessionPersistenceCoordinator.realignAfterWake()`) is `async`, chained on `pendingWake`, and is
  deferred while a reset holds the store.
- The preferences outside the store live in `UserDefaults.standard` under `FocusBarPreferenceKeys`;
  `FocusBarPreferenceKeys.all` is what a reset clears and what `LocalDataResetCompletenessTests`
  checks (`app-chrome-settings` ADR-0001, ADR-0004).
- The gate is `make vet && make test`. The test host cannot deliver a real system-wide key press,
  show a panel over another app or switch input sources; those are manual checks.

**Organisational.**
- One owner working with coding agents; no second human reviewer. `ROADMAP.md` Month 6 (`v1.0.0`),
  slice 2 of 4; no hard deadline. Size M, route standard (`.size`, `.route`).

**Conventions.**
- `CLAUDE.md` — architecture boundaries and writing rules: cite by symbol, never by line number;
  never claim verified when only compiled; a comment explains why.
- A system service sits behind an app-layer protocol with a production adapter and a test double
  (`LoginItemControlling` / `FakeLoginItem`, `Pasteboarding`, the notification centre seam).
- A dependency production always supplies is a required parameter, not a defaulted optional
  (`session-flow` review R7-F2).
- Tests use Swift Testing. New UI is tested through its models, not by counting hosted AppKit
  controls (`HostedToggleBridging`). Benchmarks print a `BENCH` line (`AppChromeBudgetTests`).

**Regulatory / external.**
- No network and no telemetry (N4).
- Security review: N/A, per spec §6.1 — no new authorization boundary; the privacy property is
  AC-08 and is structural (§8).

## 3. Context and scope

FocusBar is a single-user, local-only menu-bar timer. This feature lets the Engineer command it from
any app through two key combinations that macOS delivers to FocusBar alone, and answers every
delivered press with a short confirmation. The boundary that matters is the keyboard: macOS's
hot-key service is the only party that sees the Engineer's typing and hands FocusBar exactly two
combinations — FocusBar never sits on the path of any other key press.

<!-- brownfield: explorer scan 2026-12-20 — no hot-key code exists; one global mouse-down monitor
(`MenuBarController.watchOutsideClicks`) and one in-app key monitor (`LocalDataResetPrompt`), no
global key monitor; system services wired in `AppComposition.wirePersistence` behind protocols. -->

**External systems (in / out):**

| Actor or system | Type | Interaction |
|---|---|---|
| Engineer | Person | Presses the two combinations in any app; reads or hears the confirmation; turns the shortcuts on or off in the settings window |
| macOS hot-key service | System (external) | Grants or refuses each combination, delivers its key-down and key-up to FocusBar, may withhold it during protected typing (unverified, §11) |
| macOS input sources | System (external) | Report the Engineer's Latin keyboard layout, so the physical key can be labelled with the character it types |
| macOS accessibility | System (external) | Speaks each confirmation through VoiceOver |
| Other apps | System (external) | Receive the combinations whenever FocusBar does not hold them |

**C4 Context (L1):**

```mermaid
C4Context
    title global-hotkeys — System Context

    Person(engineer, "Engineer", "Runs pomodoro sessions while working in other apps")
    System(focusbar, "FocusBar", "Menu-bar timer that acts on two global shortcuts and confirms each press")
    System_Ext(hotkeys, "macOS hot-key service", "Grants combinations and delivers their presses")
    System_Ext(input, "macOS input sources", "Current and Latin keyboard layouts")
    System_Ext(ax, "macOS accessibility", "VoiceOver announcements")
    System_Ext(apps, "Other apps", "Get the combinations when FocusBar does not hold them")

    Rel(engineer, hotkeys, "Presses Control-Option-Command-P / -F")
    Rel(hotkeys, focusbar, "Delivers the two combinations only")
    Rel(focusbar, hotkeys, "Claims and releases the combinations")
    Rel(focusbar, input, "Reads the Latin layout for labels")
    Rel(focusbar, ax, "Posts each confirmation")
    Rel(hotkeys, apps, "Delivers combinations FocusBar does not hold")
```

## 4. Solution strategy

**Target surface.** `desktop-app` — the existing FocusBar app target; no new surface. The UI
architecture is unchanged (SwiftUI views over `@Observable` models, AppKit where SwiftUI cannot
reach); the one new window, the confirmation panel, is AppKit because it must not activate the app
(§8). Inline: one surface, no alternatives worth an ADR.

**Top strategic choices (the seeds for ADRs):**

1. **Registered combinations, behind a port** — FocusBar asks macOS's hot-key service for exactly
   two combinations and receives nothing else, which makes AC-08 a property of the mechanism rather
   than of a filter. The service sits behind `GlobalShortcutRegistering`, so availability, release
   and press handling are testable with a substitute (ADR-0001).
2. **A pure interpreter that can only issue popover actions** — a press, the timer facts and the
   pending finish request go into a value-type interpreter; out comes a `ShortcutCommand` (start for
   the stored length, pause, resume, start next, end early, finish overtime — a type with no Stop and
   no Convert to Break), a "press again" request or a refusal reason. Every command it returns is
   also checked against `SessionAction.validActions(for:)`, and both rules are covered by a table
   test over every state, so AC-04 holds by type and by check; the finish rules of AC-05 are the
   same table (ADR-0002).
3. **Shortcut commands carry their own origin** — `StateChangeOrigin` gains `.shortcut`, so every
   observer of state changes can tell a keystroke in another app from a click in the popover: the
   notification-permission request skips it (AC-13), the restore arbitration still counts it as the
   Engineer's (ADR-0003).
4. **Presses are queued behind the launch restore and the wake realignment** — combinations are
   claimed only after the restore; after a wake, queued presses wait for the realignment and are
   applied in order, each to the state the timer is in when it is applied, while the finish window
   is measured from the key-down times (ADR-0004).
5. **The switch lives with the other app-chrome preferences** — one key in the preferences domain,
   cleared and re-applied by the reset like the Dock icon and the menu-bar format (ADR-0005).

## 5. Building block view

The app keeps its layering: system services behind app-layer protocols, models in `@Observable`
classes on the main actor, the composition root in `AppComposition`. The new code is one folder,
`App/FocusBar/Shortcuts/`, plus changes to the eleven existing files listed below. Nothing changes
in `FocusCore` or `FocusData`.

**Internal decomposition:**

```
App/FocusBar/Shortcuts/
├── GlobalShortcut.swift                 enum startPause / finish: physical key code, modifiers, US letter
├── GlobalShortcutRegistering.swift      port: claim / release a shortcut → availability; raw key-down / key-up events with a time
├── SystemHotKeyRegistrar.swift          adapter: the macOS hot-key service + system-shortcut clash check; forwards raw events only
├── ShortcutPressFilter.swift            pure: raw down/up events → presses (a key-down while already down is a repeat, dropped)
├── KeyLabelProviding.swift              port + adapter: label a physical key from the Latin layout
├── ShortcutPressInterpreter.swift       pure: press × timer facts × pending finish → outcome
├── GlobalShortcutController.swift       @MainActor: owns registrar, interpreter, press queue, status
├── ShortcutConfirmation.swift           model: text, lifetime, replacement (injected clock)
├── ShortcutConfirmationPanel.swift      adapter: non-activating panel + accessibility announcement
└── GlobalShortcutsSection.swift         settings model + section view (switch, list, status)

Changed (eleven files):
  Session/SessionController.swift        StateChangeOrigin.shortcut; commands issued with that origin;
                                         an observable segmentGeneration bumped at every new segment,
                                         including one entered through reconcile (ADR-0002)
  Session/SessionPersistenceCoordinator  exhaustive switch on origin (.command and .shortcut bump the
                                         Engineer generation); awaitWakeSettled(); read-only
                                         history-unavailable fact
  Notifications/NotificationManager      observationPlan switches exhaustively: permission for
                                         .command only, delivery for .timer only
  Sound/SoundPlayer.swift                soundToPlay switches exhaustively: .timer only
  Popover/PopoverView.swift              PopoverSideModel exposes the draft's typed task name; a
                                         shortcut start that leaves idle calls discardTimerDraft(),
                                         a refused one keeps the draft (spec AC-01)
  Popover/ControlsView.swift             help text + accessibility hint while a shortcut is usable
  Popover/FocusPickerView.swift          the same, on the stored-length Start button
  Settings/SettingsView.swift            hosts the new shortcuts section
  AppChrome/AppChromePreferences.swift   FocusBarPreferenceKeys.globalShortcutsEnabled (in `all`)
  AppChrome/LocalDataReset.swift         re-applies the switch after the preferences are cleared
  FocusBarApp.swift                      wiring after the restore; release in `terminate`
```

**C4 Container (L2):**

One container per declared surface: the `desktop-app` is the FocusBar app process; the global
shortcuts, session control and UI named in the tree above are components inside it. The
preferences domain is drawn as the datastore it is.

```mermaid
C4Container
    title global-hotkeys — Containers

    Person(engineer, "Engineer")

    System_Boundary(fb, "FocusBar") {
        Container(app, "FocusBar app", "desktop-app: Swift 6, SwiftUI + AppKit, Carbon hot-key API", "Menu-bar timer that claims the two combinations, interprets presses, issues popover actions, shows and announces confirmations")
        ContainerDb(prefs, "Preferences domain", "UserDefaults", "The global shortcuts switch, with the other app-chrome preferences")
        ContainerDb(store, "Session store", "SwiftData", "Session history, untouched by this feature")
    }

    System_Ext(hotkeys, "macOS hot-key service", "Grants and delivers combinations")
    System_Ext(input, "macOS input sources", "Latin keyboard layout for labels")
    System_Ext(ax, "macOS accessibility", "VoiceOver")

    Rel(engineer, hotkeys, "Presses the combinations")
    Rel(hotkeys, app, "Delivers key-down / key-up of the two combinations")
    Rel(app, hotkeys, "Claims and releases")
    Rel(app, input, "Reads the layout")
    Rel(app, prefs, "Reads and writes the switch")
    Rel(app, store, "Unchanged session writes")
    Rel(app, ax, "Announces the confirmation")
```

## 6. Runtime view

**Critical flow 1: a start/pause press from another app**

```mermaid
sequenceDiagram
    actor Engineer
    participant HotKeys as macOS hot-key service
    participant Shortcuts as GlobalShortcutController
    participant Interp as ShortcutPressInterpreter
    participant Session as SessionController
    participant Panel as Confirmation panel
    Engineer->>HotKeys: presses Control-Option-Command-P
    HotKeys->>Shortcuts: key-down (start/pause, time)
    Shortcuts->>Shortcuts: queue the press, then wait up to 2 s for a pending wake realignment
    Shortcuts->>Interp: press + timer facts + pending finish
    Interp-->>Shortcuts: perform .pause (lapses any pending finish)
    Shortcuts->>Session: pause, origin .shortcut
    Session-->>Shortcuts: new state (focus paused, 12:34)
    Shortcuts->>Panel: show "Focus paused · 12:34" (replaces any earlier one)
    Panel-->>Engineer: confirmation on the pointer's display, announced
```

**Critical flow 2: finish by two presses**

```mermaid
sequenceDiagram
    actor Engineer
    participant Shortcuts as GlobalShortcutController
    participant Interp as ShortcutPressInterpreter
    participant Session as SessionController
    participant Panel as Confirmation panel
    Engineer->>Shortcuts: finish key-down at t0 (focus running)
    Shortcuts->>Interp: press + facts
    Interp-->>Shortcuts: arm finish request (segment, t0)
    Shortcuts->>Panel: "Press again to end the focus early" for 2 s
    alt second key-down before t0 + 2 s, same focus, no pause or start/pause press between
        Engineer->>Shortcuts: finish key-down at t1
        Shortcuts->>Interp: press + facts
        Interp-->>Shortcuts: perform .endEarly
        Shortcuts->>Session: endEarly, origin .shortcut
        Session-->>Shortcuts: resting, partial focus recorded
        Shortcuts->>Panel: "Focus ended early · recorded"
    else request lapsed (time, pause, roll into overtime, start/pause press)
        Interp-->>Shortcuts: request dropped, the next press is handled afresh
        Shortcuts->>Panel: dismiss the "press again" confirmation at the lapse
    end
```

### Flows added by `sequences`

Participants are generic: `<ui>` is the popover, menu bar, settings window and confirmation panel;
`<service>` is the app's shortcut and session logic; `<external-system>` is macOS (hot-key service,
input sources, accessibility); `<data-store>` is the preferences domain. No flow writes session data.

### A start/pause press from idle or while resting

```mermaid
sequenceDiagram
    actor Engineer
    participant OS as external-system (macOS)
    participant Svc as service
    participant UI as ui
    Note over Engineer,UI: shortcuts on and claimed, another app active
    Engineer->>OS: presses the start/pause combination
    OS->>Svc: key-down with its time
    alt a reset holds the start latch
        Svc->>UI: confirmation "Starting waits for the reset to finish"
    else idle
        Svc->>UI: reads the typed task name from the popover draft
        Svc->>Svc: starts a focus of the stored length, origin shortcut
        Svc->>UI: empties the draft, menu bar shows the focus
        Note over Svc: no notification-permission request for a shortcut origin
        alt history could not be opened this launch
            Svc->>UI: confirmation "Focus started · 25:00" plus the history notice, 4 s
        else history available
            Svc->>UI: confirmation "Focus started · 25:00", 2 s
        end
    else resting between segments
        Svc->>Svc: starts the next segment, origin shortcut
        Svc->>UI: confirmation names the new segment and its time
    end
    UI->>OS: posts the confirmation as an announcement
    Note over Engineer,UI: the active app stays active
```

### A press that does nothing

```mermaid
sequenceDiagram
    actor Engineer
    participant OS as external-system (macOS)
    participant Svc as service
    participant UI as ui
    Engineer->>OS: holds a combination down
    OS->>Svc: key-down, then repeats while held
    Svc->>Svc: the press filter keeps the first key-down, drops the repeats
    alt start/pause during overtime
        Svc->>UI: confirmation "Overtime ends with Finish or Convert to Break"
    else finish while idle or resting
        Svc->>UI: confirmation "No focus to finish"
    else finish on a paused focus
        Svc->>UI: confirmation "Resume the focus before finishing it"
    else finish on a break, running or paused
        Svc->>UI: confirmation "A break is paused or stopped from the menu bar"
    end
    Note over Svc: the timer is unchanged in every branch
```

### Turning the shortcuts on or off, and a combination macOS refuses

```mermaid
sequenceDiagram
    actor Engineer
    participant UI as ui
    participant Svc as service
    participant Prefs as data-store (preferences)
    participant OS as external-system (macOS)
    Engineer->>UI: turns the switch off
    UI->>Svc: shortcuts off
    Svc->>Prefs: saves off at once
    Svc->>OS: releases both combinations
    UI-->>Engineer: switch off, popover help text no longer names them
    Engineer->>UI: turns the switch on
    UI->>Svc: shortcuts on
    Svc->>Prefs: saves on at once
    Svc->>OS: asks for each combination and checks enabled system shortcuts
    alt both granted
        UI-->>Engineer: both listed as available, labelled from the Latin layout
    else one refused or clashing with a system shortcut
        UI-->>Engineer: that one unavailable with the reason, the other available
    end
    Note over UI: the section always says shortcuts may not work during protected typing
```

### Launch, wake and quit

```mermaid
sequenceDiagram
    participant OS as external-system (macOS)
    participant Svc as service
    participant Prefs as data-store (preferences)
    Note over Svc: launch, the restore of a running session in progress
    Svc->>Svc: waits for the launch restore to finish
    Svc->>Prefs: reads the switch, absent means on
    Svc->>OS: claims both combinations if on
    Note over OS,Svc: the Mac wakes
    OS->>Svc: key-down during the wake realignment
    alt realignment settles within 2 s
        Svc->>Svc: applies the press to the caught-up state
    else still realigning after 2 s
        Svc->>Svc: refuses, confirmation "FocusBar is catching up after sleep, press again"
    end
    Note over OS,Svc: the Engineer quits
    Svc->>OS: releases both combinations in the quit sequence
```

### A reset turns the shortcuts back on

```mermaid
sequenceDiagram
    actor Engineer
    participant UI as ui
    participant Svc as service
    participant Prefs as data-store (preferences)
    participant OS as external-system (macOS)
    Note over Engineer,OS: shortcuts off, the Engineer confirms a reset
    Svc->>Prefs: the reset clears every FocusBar preference, the switch included
    alt the data was removed
        Svc->>Svc: re-applies the switch, now absent so on
        Svc->>OS: claims both combinations
        UI-->>Engineer: an open settings window shows the switch on
    else the reset failed
        Note over Svc,Prefs: nothing was cleared, the switch stays off
    end
```

### The input source changes

```mermaid
sequenceDiagram
    actor Engineer
    participant OS as external-system (macOS)
    participant Svc as service
    participant UI as ui
    Engineer->>OS: switches to another input source
    OS->>Svc: input source changed
    Svc->>OS: reads the Latin keyboard layout
    alt a Latin layout exists
        Svc->>UI: labels each key by the character it types there
    else no Latin layout
        Svc->>UI: labels each key by its US letter
    end
    Engineer->>OS: presses the same physical keys
    OS->>Svc: key-down, unchanged by the input source
```

### Coverage

| Spec item | Where it is shown |
|---|---|
| US-01 | "A start/pause press from idle or while resting"; Critical flow 1 |
| US-02 | Critical flow 2 |
| US-03 | every flow's confirmation; "A press that does nothing" |
| US-04 | "Turning the shortcuts on or off…"; "A reset turns the shortcuts back on" |
| US-05 | "Launch, wake and quit"; "Turning the shortcuts on or off…" |
| AC-01 | Critical flow 1 (pause); "A start/pause press…" (start, start next, draft) |
| AC-02 | Critical flow 2 |
| AC-03 | the confirmation step and announcement in every flow |
| AC-04 | "A press that does nothing", four branches |
| AC-05 | Critical flow 2 (lapse branch); "A press that does nothing" (repeats) |
| AC-06 | "Turning the shortcuts on or off…" |
| AC-07 | "Turning the shortcuts on or off…", refused branch |
| AC-08 | non-runtime for its core: no facility observes other key presses (SAD §8, structural check); its settings text is the note in "Turning the shortcuts on or off…" |
| AC-09 | "Launch, wake and quit" |
| AC-10 | "A start/pause press…", latch branch |
| AC-11 | "A reset turns the shortcuts back on" |
| AC-12 | "Turning the shortcuts on or off…" (saved at once in the preferences domain, independent of the store) |
| AC-13 | "A start/pause press…", the no-permission note |
| AC-14 | "A start/pause press…", history branch |
| AC-15 | "The input source changes" |

No participant outside §5 was needed; nothing is flagged for an ADR.

## 7. Deployment view

<!-- N/A: reuses the existing app bundle and its sandbox; no new entitlement, target, helper or Info.plist key. The Carbon framework is a system framework linked by the app target. -->

## 8. Crosscutting concepts

| Concept | Convention | Where defined |
|---|---|---|
| Key privacy (AC-08) | The only key input FocusBar receives from other apps is the two registered combinations. No global or local key-event monitor and no event tap is added; `addGlobalMonitorForEvents` stays mouse-down only (`MenuBarController.watchOutsideClicks`). A source-level test fails if a key-event mask is passed to a global monitor or an event tap appears in `App/FocusBar` | ADR-0001; §10 QG-1 |
| Physical keys and labels (AC-06, AC-15) | Each shortcut is a virtual key code (the US-P and US-F positions) plus Control, Option and Command, so input-source switches never change it. Its label is the character that key types in the current ASCII-capable layout, re-read when the input source changes; the US letter when there is none | `GlobalShortcut`, `KeyLabelProviding` |
| What counts as a press (AC-05) | A key-down after a key-up of the same shortcut. A key-down while the shortcut is already down — a repeat, whether or not the service sends repeats — is dropped before the interpreter and shows nothing. The press time is the key-down's time. The adapter forwards raw events only; the rule lives in the pure `ShortcutPressFilter`, tested in the suite | `ShortcutPressFilter`, ADR-0001 |
| Same segment (AC-05) | A finish request records the timer's state case and `SessionController.segmentGeneration` when armed; it lapses when either changes — the roll into overtime, a pause, a new segment entered through a tick or a reconcile — as well as at 2 s and on a start/pause press. The controller watches both through observation tracking, so the "press again" confirmation is dismissed the moment the request lapses, not at the next press | ADR-0002 |
| Availability (AC-07) | A shortcut is available only when the service granted it and no enabled macOS system shortcut uses the same combination; anything else is unavailable, with one plain-language reason. Other apps' claims that macOS does not refuse cannot be seen (spec §8 OQ — answered here: only refusals and system-shortcut clashes are reported). Retried at launch and when the switch is turned on | `GlobalShortcutController`, ADR-0001 |
| Confirmation surface (AC-03, AC-14) | One borderless, non-activating panel, owned for the app's lifetime: never key, never main, ignores the mouse, joins all Spaces and shows over full-screen apps, placed on the screen holding the pointer. One text at a time: a newer confirmation replaces the current one and restarts its lifetime (2 s, 4 s with the history notice; the "press again" text until its request lapses). The text is posted as a high-priority accessibility announcement. The task name is never shown (spec §6.1) | `ShortcutConfirmation`, `ShortcutConfirmationPanel` |
| Command origin | Shortcut commands reach `SessionController` with origin `.shortcut`; every consumer of `StateChangeOrigin` decides explicitly what `.shortcut` means (an exhaustive switch, not `== .command`) | ADR-0003 |
| Ordering and gating | Presses are handled one at a time in arrival order on the main actor; combinations are claimed after the launch restore; each press waits for a pending wake realignment for at most 2 s, and a press still waiting then is refused with "FocusBar is catching up after sleep — press again", so a stuck realignment never holds the queue | ADR-0004 |
| Preferences and reset | The switch is `FocusBarPreferenceKeys.globalShortcutsEnabled`, default on when absent, in `FocusBarPreferenceKeys.all`; the reset clears it and the controller re-applies the default | ADR-0005 |
| Testing | Doubles in `App/FocusBarTests/Support/`: a recording registrar (grant / refuse per shortcut, emit presses), a fixed key-label provider, a recording confirmation presenter, an injected clock. Real-app checks (§10) are reported as unmeasured until run | — |
| Internationalisation | English only, like the rest of the app | — |

## 9. Architecture decisions

| # | Title | Status | Section |
|---|---|---|---|
| 0001 | Claim the two combinations from the system hot-key service behind a registrar port | Accepted | §4, §8 |
| 0002 | Interpret presses in a pure interpreter that can only issue popover actions | Accepted | §4, §6 |
| 0003 | Mark shortcut commands with a third state-change origin | Accepted | §4, §8 |
| 0004 | Queue presses behind the launch restore and the wake realignment | Accepted | §4, §6 |
| 0005 | Keep the shortcuts switch in the preferences domain and re-apply it after a reset | Accepted | §4, §8 |

ADR files live under `docs/features/global-hotkeys/adr/NNNN-<title>.md`.

## 10. Quality requirements

**QG-1. Private and permission-free by construction**
- **When:** the Engineer uses the shortcuts from installation onwards, turns the switch off, or quits.
- **Then:** "0 key presses other than the two combinations reach FocusBar; 0 permission prompts";
  "both combinations released or taken ≤ 1 s from the switch, 0 combinations held after off"; "0
  combinations held after the quit sequence" (spec §6).
- **How verify:** the source-level check of §8 (no key-event global monitor, no event tap); the
  recording registrar counting held combinations after the switch and after `AppComposition.terminate`;
  by hand in the running app — a press from another app, no prompt, a password field — reported as
  unmeasured until run.

**QG-2. No press leaves the timer in a state the Engineer did not choose**
- **When:** any sequence of presses, holds and timer-driven changes in any state.
- **Then:** "0 finishes from a single press, from a held combination's repeats, from two presses
  more than 2 s apart, across a pause, a start/pause press or the roll into overtime, or in
  different segments"; "0 cases of a shortcut shown available while not held, over every outcome
  the system's shortcut service can report" (spec §6).
- **How verify:** a table test over press sequence × timer state on `ShortcutPressInterpreter`
  (including segment-generation changes); a unit test on `ShortcutPressFilter` for held keys and
  repeats; the recording registrar refusing each combination in turn; composition tests that no combination
  is claimed before the restore task completes and that a press during a pending wake realignment
  is applied after it.

**QG-3. Every received press is answered at once**
- **When:** a press reaches FocusBar.
- **Then:** "≤ 100 ms p95 from FocusBar receiving the press to the menu-bar title and the
  confirmation reflecting the new state"; "dismissed 2 s after shown (4 s with AC-14's notice)
  unless replaced sooner; the "press again" confirmation dismissed at the moment its request lapses;
  0 changes of the active app or key window caused by it"; "≤ 20 ms on the main thread to take both
  combinations" (spec §6).
- **How verify:** an in-suite benchmark driving `GlobalShortcutController` with the recording
  registrar, one warm-up then p95 over at least 20 iterations on the CI runner, printing a `BENCH`
  line; the confirmation model's dismissal times read from an injected clock; the panel's
  `canBecomeKey`/`canBecomeMain` false and its style non-activating, asserted; the claim time
  measured in-suite. Over a full-screen app and with VoiceOver: by hand, unmeasured until run.

## 11. Risks and technical debt

| Risk / debt | Severity | Mitigation | Owner |
|---|---|---|---|
| The hot-key service is a C-era API (Carbon); Apple has kept it working in sandboxed apps but could change it | Medium | Behind `GlobalShortcutRegistering` (ADR-0001): a replacement adapter is one file; the rest of the feature is untouched | Andrii R |
| Whether registered hot keys are withheld under secure input has not been checked on this macOS. Review 2026-12-20 (F2) softened spec AC-08, the settings text, the adapter doc and the user guide to "may not work", so no text states either outcome as fact | Medium | Manual check in the running app with a terminal's secure keyboard entry and a password field; its result decides whether the texts can drop "may" — the feature observes nothing else either way | Andrii R |
| Another app's non-exclusive registration of the same combination is invisible to FocusBar; the Engineer then sees "available" while the other app may receive the press | Medium | Settings text says another app may use a combination; system-shortcut clashes are detected; the switch is the way out (spec §3) | Andrii R |
| The test host cannot deliver real presses, show the panel over another app's full-screen window or switch input sources | Medium | Everything behind the ports is tested with doubles; a manual checklist (§10 QG-1, QG-3) is run and reported in the part report, unmeasured until then | Andrii R |
| A wake realignment that hangs would hold the press queue; `realignAfterWake()` itself has no time limit | Low | Each press waits at most 2 s and is then refused with a "press again" confirmation (ADR-0004); the realignment's own lack of a bound is pre-existing and unchanged | Andrii R |
| `LocalDataResetCompletenessTests` checks only keys listed in `FocusBarPreferenceKeys.all`; a key added outside it would survive a reset unseen | Low | The new key is added to `all` and the controller's own test reads the key through `FocusBarPreferenceKeys` | Andrii R |
| The spec §7 dogfood window (14 days) is not run, like those of the earlier releases | Low | Carried as debt and reported as "not run" | Andrii R |

**Accepted debt (acceptable in v1, plan to fix later):**
- No remapping (spec §3): an Engineer whose combination clashes turns both shortcuts off.
- The confirmation is English only, like the rest of the app.

## 12. Glossary

| Term | Meaning |
|---|---|
| Global shortcut | One of FocusBar's two fixed combinations, acted on while another app is active (feature `CONTEXT.md`) |
| Press | One key-down of a shortcut's letter key after its key-up; repeats are not presses |
| Press again to finish | Finish acts on a second press within 2 s in the same running focus or overtime, with no pause or start/pause press between |
| Shortcut confirmation | The brief, non-activating, announced message after every press FocusBar receives |
| Unavailable shortcut | A combination macOS refused, or that an enabled macOS system shortcut already uses |
| Protected typing | Another app's secure keyboard entry; macOS may withhold presses while it lasts (unverified, §11) |
| Registrar | The `GlobalShortcutRegistering` port and its system adapter |
| Shortcut origin | `StateChangeOrigin.shortcut` — a state change caused by a global-shortcut press |
