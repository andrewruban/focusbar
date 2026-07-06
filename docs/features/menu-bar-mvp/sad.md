---
status: Draft
owner: "Tech Lead"
reviewers: ["Tech Lead", "PM"]
updated_at: "2026-07-06"
feature_size: "S"
target_surfaces: [desktop-app]  # §4 decision — a single native macOS menu-bar app. Read (never re-derived) by api/sequences/tasks/plan-tests/review → _shared/surfaces.md
---

# Software Architecture Document — menu-bar-mvp

<!-- Bootstrap scaffold — sections filled one at a time by the Socratic walk. -->

## 1. Introduction and goals

**Intent.** menu-bar-mvp is the **first user-facing surface** over the finished, headless `timer-core`
engine: a macOS **menu-bar** presence that always shows the current timer state (a per-state glyph +
`mm:ss`, with overtime as a visibly distinct signed `+mm:ss`) and a left-click **popover** that offers
exactly the commands valid in the current state, plus an ephemeral focus-duration picker. It lets the
launch-target **Engineer** drive a full `focus → overtime → break → focus` deep-work session by hand,
without a main window. It is the Month-1 MVP gate — the first clickable, tagged `v0.1.0` build.

**Top-3 quality goals (1-liners; full scenarios in §10):**

1. **Truthful, timely display** — the menu-bar title and popover reflect the engine's actual state within ≤ 1 s, overtime always rendered as the distinct signed indicator.
2. **Zero idle cost** — 0 scheduled host advances (no wakeups) while idle / paused / awaiting-next; ≤ 1 % CPU when not counting.
3. **Shippable stability** — 0 crashes across a full manual `focus → overtime → break → next` loop; a dev-signed `v0.1.0` launches on a clean macOS account.

**Stakeholders.**

| Role | Interest | Sign-off owner? |
|---|---|---|
| Engineer | Runs deep-work sessions from the menu bar; the sole human actor | No |
| Tech Lead | SAD approval; owns the host-loop + menu-bar architecture | Yes |
| PM | Consulted on §10 quality goals and §11 risk severities | No |

<!-- Decision overrides (¶4) — populated by the critic resolution loop, empty otherwise. -->

## 2. Constraints

**Technical.**
- **Swift 6** (Swift 6 language mode), **macOS 14.0+** minimum (`docs/architecture-map.md` §Stack — Observation, `SMAppService`, Swift Testing all require it).
- **SwiftUI + AppKit** for UI; **`NSStatusItem`** for the menu-bar item; **no web views** for core UI (`focusbar_v1_plan.md` N3). No third-party UI kit.
- Depends on the **frozen `FocusCore.TimerEngine`** value-struct SDK — public contract `docs/features/timer-core/contracts/public-api.md`. This feature **consumes it unchanged** (spec §3: no engine change) and is a non-concurrent reducer the host confines to one actor (contract §4).
- **Constructor-injected `Clock`** (`FocusCore.Ports/Clock.swift`) — the app injects a real wall-clock; tests inject a controllable one. Core logic never calls `Date()`.
- **In-memory only** — no SwiftData, no persistence this feature (spec §3, N1 is Month 2). App Sandbox **on** (`focusbar_v1_plan.md` §9). **No network** (N4).
- **XcodeGen** — the `.xcodeproj` is generated from `project.yml` and git-ignored; never hand-edited (ADR-0004 upstream).

**Organisational.**
- **Month 1 / `v0.1.0`** milestone — **hard**: this is the MVP gate; nothing is demoable or shippable until this surface exists (spec §1 ¶2).
- Effort budget: **size S** (`.size`) — a thin app layer over a frozen engine; no new core logic.
- Small team; Tech Lead drives, PM consulted on §10/§11.

**Conventions.**
- `docs/architecture-map.md` §Conventions — **hexagonal / ports-and-adapters**; the app composes concrete adapters at `@main` and injects them; **core imports no AppKit**.
- **`@Observable` view models** read core via Observation; no event bus (v1).
- Typed `throws` with a per-package error enum; the UI maps errors to user-facing alerts. No `fatalError` on recoverable paths.
- **Swift Testing** (`@Test`/`#expect`) for headless logic with an injected clock; XCTest/XCUITest reserved for app-level UI. **SwiftFormat + SwiftLint**.

**Regulatory / external.**
- N/A — offline, on-device, single local user, no accounts, no PII, no network (`focusbar_v1_plan.md` §9, N4). App Sandbox on; the optional task title is opaque in-memory free text, never stored or transmitted.

## 3. Context and scope

FocusBar is a **single-user, offline, on-device** macOS app. Its only human actor is the **Engineer**,
who reads the timer from the always-visible menu-bar title and drives the session from a left-click
popover. It runs entirely inside one process against the reused `FocusCore` engine; it talks to **no
network, no third-party service, and no other process** (deliberate — N4, App Sandbox on). The trust
boundary is the process itself: the only input is the Engineer's clicks and the optional task title
(opaque, in-memory), and the only "external" dependency is the macOS windowing environment that hosts
the status item and delivers clicks + the system wall-clock.

For **v0.1.0 the app is a menu-bar-only agent** (`LSUIElement` / `.accessory` activation policy): no
Dock icon, no app-switcher entry, no main window — the status item is the whole UI (spec §8 resolved).

<!-- brownfield: FocusCore (timer-core) is materialized + frozen at Packages/FocusCore; the App/ target
     and project.yml do not yet exist — this feature scaffolds the app layer around the existing SDK.
     Repo conventions (hexagonal, ports, @Observable, injected Clock) per docs/architecture-map.md. -->

**External systems (in / out):**

| Actor or system | Type | Interaction |
|---|---|---|
| Engineer | Person | Reads the menu-bar title; opens the popover; issues session commands and the ephemeral focus-duration choice |
| macOS menu-bar host | System (external) | Hosts the `NSStatusItem`, renders the title, delivers status-item clicks, drives the run loop, supplies the wall-clock |
| `FocusCore` engine | System (internal, reused) | The frozen `TimerEngine` value-struct SDK the app commands + observes (contract `timer-core/contracts/public-api.md`) |
| Network / third-party | — | **None** — deliberate; no network, telemetry, or external service in v1 (N4) |

**C4 Context (L1):**

```mermaid
C4Context
    title menu-bar-mvp — System Context

    Person(engineer, "Engineer", "Runs deep-work focus sessions from the menu bar")

    System(focusbar, "FocusBar", "macOS menu-bar app: always-visible timer title + left-click popover controls over the timer engine")

    System_Ext(macos, "macOS menu-bar host", "Hosts the status item, delivers clicks, drives the run loop, supplies the wall-clock")

    Rel(engineer, focusbar, "Reads timer state; issues session commands", "clicks / popover")
    Rel(focusbar, macos, "Renders title; observes clicks; reads current time", "AppKit / status bar")
```

The context is deliberately small: the **Engineer** interacts only with **FocusBar**, which depends
only on the **macOS menu-bar host** for its presence, its input, and the current time. There is no
network, no external service, and no second actor — every session runs and dies inside the one
process. The `FocusCore` engine is not a separate context system: it is a value-type library compiled
into FocusBar (an internal container, shown in §5), not an out-of-process dependency.

## 4. Solution strategy

**Target surface: `desktop-app`** (single). Derived from spec §1 "for whom" (the Engineer, on a macOS
menu bar) + the architecture map — one native macOS app, no other surface. Single surface, so
downstream stages gate to: `api` → this app *consumes* the frozen `timer-core` `public-api.md` (it
authors no new contract); `sequences` → UI-driven flows; `tasks` → `ui` layer; `plan-tests` →
component + e2e-through-UI tiers on top of the host-loop unit tests.

**UI architecture (desktop-app): native SwiftUI + AppKit — constrained, not an open choice.** N3 forbids
web views and the architecture map fixes native SwiftUI + AppKit with no third-party UI kit, so
cross-platform / web delivery is ruled out by an existing constraint (no ADR — a strategy an existing
constraint already excludes is not a legitimate alternative). The popover content is SwiftUI; AppKit is
used only for the menu-bar plumbing (§5). This reuses the repo's existing UI foundation (system
materials, SF Symbols, `@Observable` view models — `architecture-map.md` §Frontend); it introduces no
new design system.

**Top strategic choices (the ADR seeds):**

1. **Host the engine in an `@Observable @MainActor` session controller (ADR-0001).** A `final class
   SessionController` (marked `@Observable`, `@MainActor`) owns the value-type `TimerEngine`, calls its
   `mutating` commands, and re-reads `state` after each — the single seam the status item and the SwiftUI
   popover both observe. This satisfies the contract's "host confines all calls to one actor" (§4) and the
   map's "`@Observable` view models" convention; the rejected alternatives are Combine's `ObservableObject`
   (the older pattern the map moved off) and a controller-less value-state (which has no home for the tick
   loop or the AppKit status item).
2. **Drive the tick with an async `Task` loop gated on counting states (ADR-0002).** On entering a counting
   state (`focus` / `overtime` / `breakRunning`) the controller starts a `Task` that sleeps ~1 s and calls
   `engine.tick()`; on any transition to a non-counting state (`idle` / `paused` / `awaitingNext`) it
   cancels the `Task`. No timer is retained when not counting, so the host schedules **0 wakeups** while
   idle/paused/awaiting-next — the top-3 "zero idle cost" NFR falls out structurally. The rejected
   alternatives are a Foundation `Timer` (retains a RunLoop source; leaks wakeups if a transition forgets to
   invalidate) and a `DispatchSourceTimer` (heavier, no MainActor affinity — overkill for a 1 Hz UI tick).
3. **Build the menu bar with `NSStatusItem` + an `NSPopover`-hosted SwiftUI view (ADR-0003).** An AppKit
   `NSStatusItem` renders the always-visible attributed monospaced-digit title; its button toggles an
   `NSPopover` whose content is a SwiftUI view via `NSHostingController`. This gives full control over live
   title formatting (`mm:ss`, signed `+mm:ss`, per-state glyph, no width jitter) and popover open/close, and
   matches the map's named `MenuBarController` (AppKit / `NSStatusItem`). The rejected alternative is SwiftUI
   `MenuBarExtra` (less code, but weaker control over popover behaviour and precise attributed-title
   rendering; the map did not pick it).

**State-held-in-memory-only (spec §3, N1).** The `SessionController` holds the engine in memory; there is
no `snapshot()`/`reconcile()` persistence wiring this feature — quitting loses the session (accepted debt,
§11). The five non-focus `AppSettings` are **fixed MVP defaults** (overtime on, auto-start off, 5-min
short / 15-min long break, long break every 4 focuses); only the focus duration is Engineer-chosen via the
ephemeral picker. The controller constructs one `AppSettings` per `start` from those fixed defaults + the
picked focus duration; `updateSettings` is not exercised in the MVP (finding-F5 territory upstream — noted
in §11).

Each tactical decision in later sections traces to one of these seeds; any that contradicts one is
surfaced in §11.

## 5. Building block view

**Style: hexagonal / ports-and-adapters** — the repo convention (`architecture-map.md` §Conventions), no
divergence. The app target is the **composition root**: at `@main` it builds a real `Clock` adapter and
the `SessionController`, wires the frozen `FocusCore.TimerEngine` behind it, and sets the `.accessory`
activation policy (menu-bar-only, §3). All UI observes the one controller; the core imports no AppKit.
`FocusCore` ships only the `Clock` *protocol* (no concrete adapter), so the app provides a `SystemClock`.

**Internal decomposition** (`App/FocusBar/` — new; `Packages/FocusCore/` is reused unchanged):

```
App/FocusBar/
├── FocusBarApp.swift          @main composition root: builds SystemClock + SessionController;
│                              sets .accessory (LSUIElement) policy; owns the MenuBarController
├── Session/
│   └── SessionController.swift @Observable @MainActor host (ADR-0001): owns TimerEngine, drives the
│                              async tick loop gated on counting states (ADR-0002); exposes `state`,
│                              the display model, and the state-valid action set; builds AppSettings
│                              from the fixed MVP defaults + the picked focus duration
├── MenuBar/
│   ├── MenuBarController.swift NSStatusItem + NSPopover + NSHostingController (ADR-0003)
│   └── TitleFormatter.swift    state → attributed title: glyph + mm:ss (unbounded min) /
│                              signed +mm:ss overtime / glyph + "Ready" for idle & awaitingNext
├── Popover/                    SwiftUI content (native, N3)
│   ├── PopoverView.swift        root: switches on state, renders only the valid controls (AC-04)
│   ├── ControlsView.swift       state-valid command buttons → SessionController commands
│   └── FocusPickerView.swift    ephemeral quick-picks + custom-minutes field; blocks empty/zero/
│                              negative/non-numeric, accepts positive fractional minutes (AC-03)
└── System/
    └── SystemClock.swift        Clock port adapter over the wall-clock (supplies `Instant` = now)
```

**C4 Container (L2):**

```mermaid
C4Container
    title menu-bar-mvp — Containers

    Person(engineer, "Engineer", "Runs deep-work sessions from the menu bar")

    System_Ext(macos, "macOS menu-bar host", "Status bar, run loop, wall-clock")

    Container_Boundary(app, "FocusBar — menu-bar app") {
        Container(menubar, "MenuBarController", "AppKit / NSStatusItem + NSPopover", "Always-visible attributed title; hosts the popover (ADR-0003)")
        Container(popover, "Popover UI", "SwiftUI", "State-valid controls + ephemeral focus-duration picker")
        Container(controller, "SessionController", "Swift / @Observable @MainActor", "Owns TimerEngine; async tick loop gated on counting states (ADR-0001/0002)")
        Container(clock, "SystemClock", "Swift / Clock adapter", "Wall-clock Instant; injected into the engine")
        Container(engine, "TimerEngine", "Swift / FocusCore (reused SDK)", "Frozen value-struct reducer; state + commands")
    }

    Rel(engineer, menubar, "Reads title; clicks to open popover")
    Rel(menubar, popover, "Hosts via NSHostingController")
    Rel(menubar, controller, "Observes state for the title")
    Rel(popover, controller, "Issues commands; reads valid actions + state")
    Rel(controller, engine, "Mutating commands; re-reads state")
    Rel(controller, clock, "Injects into engine")
    Rel(engine, clock, "Reads now", "port")
    Rel(menubar, macos, "Renders title; receives clicks", "AppKit")
```

The one **FocusBar** container (the declared `desktop-app` surface) decomposes into: the
**MenuBarController** (AppKit status item + popover host), the SwiftUI **Popover UI** (state-valid
controls + focus picker), the **SessionController** (the `@Observable @MainActor` seam that owns the
engine and drives the tick loop), a **SystemClock** adapter, and the reused **TimerEngine** value struct.
The Engineer only ever touches the MenuBarController; every command flows Popover → SessionController →
TimerEngine, and every title update flows TimerEngine → SessionController → MenuBarController. The engine's
only time dependency is the injected `SystemClock`; the app's only external dependency is the macOS
menu-bar host.

## 6. Runtime view

design seeds the two primary flows; the `sequences` stage then covers every remaining §5 AC (pause/resume,
cancel, early-end of focus vs break, invalid focus input, the truthful-display invariant) with no cap.

**Critical flow 1: drive the full loop from the menu bar (AC-01/02/04/07)**

```mermaid
sequenceDiagram
    actor Engineer
    participant MB as MenuBarController
    participant PV as Popover UI
    participant SC as SessionController
    participant Eng as TimerEngine
    Engineer->>MB: Click status item
    MB->>PV: Show popover (idle → Start + focus picker)
    Engineer->>PV: Pick focus length, Start
    PV->>SC: start focus (duration, optional title)
    SC->>Eng: start(settings, title)
    Eng-->>SC: state = focus, counting down
    SC->>SC: start async tick loop (now counting)
    SC-->>MB: title = glyph + mm:ss (updates within 1 s)
    loop every ~1 s while counting
        SC->>Eng: tick()
        Eng-->>SC: updated remaining
    end
    Note over Eng: remaining reaches zero, overtime on
    Eng-->>SC: state = overtime, counting up
    SC-->>MB: title = signed +mm:ss
    Engineer->>PV: Convert to break (offered only in overtime)
    PV->>SC: convert to break
    SC->>Eng: convertToBreak()
    Eng-->>SC: emits FocusSession; state = break running
    Note over Eng: break reaches zero, auto-start off
    Eng-->>SC: state = awaitingNext (next: focus)
    SC->>SC: cancel tick loop (no longer counting)
    Engineer->>PV: Start next
    PV->>SC: start next
    SC->>Eng: startNext()
    Eng-->>SC: state = focus, next cycle segment
    SC->>SC: restart tick loop
```

**Critical flow 2: cadence gating — 0 wakeups when not counting (spec §6 NFR)**

```mermaid
sequenceDiagram
    participant SC as SessionController
    participant Loop as Async tick Task
    participant Eng as TimerEngine
    Note over SC: on any transition INTO a counting state (focus / overtime / break running)
    SC->>Loop: start Task
    loop while not cancelled
        Loop->>Loop: await sleep ~1 s
        Loop->>Eng: tick()
        Eng-->>Loop: updated state
        Loop->>SC: publish state (title + popover refresh)
    end
    Note over SC: on any transition to idle / paused / awaitingNext
    SC->>Loop: cancel()
    Note over SC,Loop: no Task retained ⇒ 0 scheduled wakeups, ≤ 1% CPU
```

**Critical flow 3: invalid focus input is blocked (AC-03 / US-04)**

```mermaid
sequenceDiagram
    actor Engineer
    participant MB as MenuBarController
    participant PV as Popover UI
    participant SC as SessionController
    participant Eng as TimerEngine
    Note over Eng: precondition — no session running (idle)
    Engineer->>MB: Click status item
    MB->>PV: Show popover (idle → Start + focus picker)
    Engineer->>PV: Enter focus length, Start
    alt empty / zero / negative / non-numeric
        PV->>PV: reject before commanding the engine
        PV-->>Engineer: show "a positive focus length is required"
        Note over Eng: no start issued — state stays idle, no session begins
    else positive (incl. fractional, e.g. 0.1 min = 6 s)
        PV->>SC: start focus (duration, optional title)
        SC->>Eng: start(settings, title)
        Note over SC,Eng: engine guard also rejects non-positive → TimerError.nonPositiveFocusDuration (defence in depth)
        Eng-->>SC: state = focus, counting down
        SC->>SC: start async tick loop (now counting)
        SC-->>MB: title = glyph + mm:ss
    end
```

**Critical flow 4: pause and resume a running focus (AC-04 pause·resume / AC-05 frozen display / US-03·US-05)**

```mermaid
sequenceDiagram
    actor Engineer
    participant MB as MenuBarController
    participant PV as Popover UI
    participant SC as SessionController
    participant Eng as TimerEngine
    Note over Eng: precondition — a focus is running (counting), tick loop active
    Engineer->>MB: Click status item
    MB->>PV: Show popover (focus → Pause + End early)
    Engineer->>PV: Pause (offered only while a focus runs)
    PV->>SC: pause
    SC->>Eng: pause()
    Eng-->>SC: state = paused, remaining frozen
    SC->>SC: cancel tick loop (no longer counting)
    SC-->>MB: title = frozen mm:ss (does not tick down)
    Note over SC,MB: while paused no tick() fires ⇒ time stays frozen (AC-05); 0 wakeups (ties to flow 2)
    Engineer->>PV: Resume (offered only when paused)
    PV->>SC: resume
    SC->>Eng: resume()
    Eng-->>SC: state = focus, counting again
    SC->>SC: restart tick loop
    SC-->>MB: title resumes counting mm:ss (within 1 s)
```

**Critical flow 5: end a segment early — focus records a partial, break discards (AC-04 / US-03)**

```mermaid
sequenceDiagram
    actor Engineer
    participant MB as MenuBarController
    participant PV as Popover UI
    participant SC as SessionController
    participant Eng as TimerEngine
    Note over Eng: precondition — a segment is running (focus or break), tick loop active
    Engineer->>MB: Click status item
    MB->>PV: Show popover (running → End early / Stop)
    Engineer->>PV: End early (state-valid stop/discard)
    alt a focus is running
        PV->>SC: end focus early
        SC->>Eng: endFocus()
        Note over Eng: emits a partial FocusSession (in memory only — not persisted, N1)
        Eng-->>SC: state advances to the next segment (per the cycle)
    else a break is running
        PV->>SC: stop / discard break
        SC->>Eng: cancel()
        Eng-->>SC: break discarded; state = idle
    end
    SC->>SC: re-gate tick loop on the new state (cancel if non-counting, per ADR-0002)
    SC-->>MB: title refreshes to the new state
```

> **Runtime-view notes (flags, not decisions):**
> - **Participants** use the design-seeded concrete §5 component names (`MenuBarController` / `Popover UI` / `SessionController` / `TimerEngine`) rather than the generic sequence vocabulary — deliberate, for coherence with the two design-seeded flows (1–2). No new participant beyond §5 was needed.
> - **No persist steps / no `data-store`:** state is **in-memory only** (§3, N1). No mutating step reaches persistence — the partial `FocusSession` emitted in flow 5 lives in memory and is dropped on quit. **Signal for `data-model`: no schema change → fast-lane eligible** (`↳ or /sdd:api`).
> - The exact frozen-engine state after `endFocus()` (flow 5) is generalized as "advances to the next segment per the cycle"; pin it against the `timer-core` contract at `tasks`/`implement` time — not ADR-worthy.

## 7. Deployment view

A single **macOS `.app` bundle** running on the Engineer's Mac (macOS 14.0+) — no servers, replicas,
background daemons, or network endpoints (N4, Sandbox on). This is the **first** FocusBar packaging: the
`.xcodeproj` is generated by XcodeGen from `project.yml` (git-ignored), built via
`xcodebuild -scheme FocusBar`, and shipped for the KPI as a **dev-signed `v0.1.0` DMG** that must launch
on a clean macOS user account. The app runs as an `.accessory` (`LSUIElement`) agent — a menu-bar
presence with no Dock icon or main window (§3).

**Monitoring:**
- **No in-app telemetry** — deliberate (N4); nothing is measured or transmitted at runtime.
- **Idle cost** verified out-of-band: an **Activity Monitor** spot-check confirms ≤ 1 % CPU / no wakeups when not counting; a unit test asserts the tick `Task` is cancelled in non-counting states.
- **Cadence + drive accuracy** verified by an injected-`Clock` host-drive test (≤ 1 s), not a live metric.
- CI runs `xcodegen generate` + `swift test` (core) + `xcodebuild … test` (app) on each build.

**Scaling thresholds:**
- Single-user desktop — **no horizontal scale**. The only "scale" edge is a very large focus/overtime value: the title formatter renders unbounded minutes as fixed `mm:ss` / signed `+mm:ss` (e.g. `200:00`, `+615:23`) with no `h:mm:ss` rollover and no overflow (§6.1).

## 8. Crosscutting concepts

Concepts adhere to the repo conventions (`architecture-map.md` §Conventions) with no override; the two
feature-specific patterns are the **state-validity guard** and **title formatting**.

| Concept | Convention | Where defined |
|---|---|---|
| Concurrency / threading | All `TimerEngine` + UI access confined to `@MainActor` on the `SessionController` — satisfies the contract's one-actor rule; no locking (ADR-0001). | §4 · ADR-0001 |
| Cadence / lifecycle | Async `Task` tick loop started on entering a counting state, cancelled on leaving — 0 wakeups when not counting (ADR-0002). | §4 · ADR-0002 |
| State-validity guard | `SessionController` derives the valid action set from the current `TimerState` case; the popover renders **only** those controls (AC-04). Extra/duplicate clicks are backstopped by the engine's silent no-op contract (`timer-core` ADR-0005). | §5 `SessionController` / `PopoverView` |
| Error handling | The only engine error is `TimerError.nonPositiveFocusDuration`; the focus picker catches it and shows the AC-03 plain-language message ("a positive focus length is required"). UI maps errors to user-facing text — repo convention. | §5 `FocusPickerView` |
| Title formatting | `TitleFormatter`: glyph + fixed `mm:ss` (unbounded minutes), overtime as signed `+mm:ss`, and `idle`/`awaitingNext` as glyph + "Ready" (no timer). Monospaced digits to avoid width jitter. | §5 `TitleFormatter` |
| Time | Engine reads only the injected `Clock`; the app supplies a `SystemClock` adapter over the wall-clock; tests inject a controllable clock. Never `Date()` in logic. | §5 `SystemClock` · repo convention |
| Accessibility | Basic VoiceOver labels/values on the status-item title and every popover control, plus Dynamic Type + light/dark (N3/N5). MVP-scope crosscutting convention, not a new AC (design decision, low blast radius). | §5 Popover / MenuBar |
| Observability / logging | No telemetry or network (N4); minimal `os_log` for dev diagnostics only. No metrics, alerts, or tracing (single-user offline app). | §7 |
| ID strategy | N/A for this feature — `FocusSession.id` (`UUID`) is owned and generated by the frozen engine, not the app. | `timer-core` contract |
| Internationalisation | N/A — single language (en) for v1. | — |

## 9. Architecture decisions

| # | Title | Status | Section |
|---|---|---|---|
| 0001 | Hold the engine in an @Observable @MainActor session controller | Accepted | §4 |
| 0002 | Drive the tick with an async Task loop gated on counting states | Accepted | §4 |
| 0003 | Build the menu bar with NSStatusItem and an NSPopover-hosted SwiftUI view | Accepted | §4 |

ADR files live under `docs/features/menu-bar-mvp/adr/NNNN-<title>.md`.

## 10. Quality requirements

Each top-3 goal from §1 expanded into a full scenario; numbers are quoted verbatim from spec §6 NFR.

**QG-1. Truthful, timely display**
- **When:** the engine's state advances or changes (counting down, crossing into overtime, pausing), or the Engineer clicks the status item.
- **Then:** the menu-bar title and popover reflect the engine's actual state **within ≤ 1 s** (N2); overtime always shows the **distinct signed `+mm:ss`** indicator (never an ordinary countdown); a paused session shows a **frozen** time; and the popover appears **within ≤ 150 ms** of a status-item click.
- **How verify:** injected-`Clock` host-drive test asserting the rendered title per state within ≤ 1 s; a drive-accuracy test that reported time stays within ≤ 1 s of true wall-clock over a full session; manual / Instruments spot-check for the ≤ 150 ms popover.

**QG-2. Zero idle cost**
- **When:** the session is idle, paused, or awaiting the next segment (not counting).
- **Then:** **0** scheduled host advances (no wakeups) and **≤ 1 % CPU**.
- **How verify:** a unit test asserts the tick `Task` is cancelled (no `tick()` fires) in every non-counting state; an Activity Monitor spot-check confirms ≤ 1 % CPU when not counting.

**QG-3. Shippable stability**
- **When:** an Engineer drives a full manual `focus → overtime → break → next` loop, then installs the build on a clean macOS user account.
- **Then:** **0 crashes** across the loop; a **dev-signed `v0.1.0`** DMG launches and runs.
- **How verify:** a manual smoke run of the full loop + the CI build/test pipeline (`swift test` core + `xcodebuild … test` app); a clean-account DMG launch check for the MVP-ship KPI (§7 §metrics).

## 11. Risks and technical debt

| Risk / debt | Severity | Mitigation | Owner |
|---|---|---|---|
| Open architectural decision: right-click status-item quick actions (v1 plan R8) in M1? | Open question | Resolve before `tasks`; MVP default is **left-click popover only** (spec §8) | Tech Lead |
| First app packaging is new end-to-end — `project.yml` (XcodeGen), code-signing, the `.accessory`/`LSUIElement` plist, and a launchable DMG have never been exercised | Medium | Stand up `project.yml` + a dev-signed DMG early; the "`v0.1.0` launches on a clean macOS account" KPI (§7) is the gate | Tech Lead |
| Title could jitter or overflow for very large focus/overtime values | Low | Monospaced-digit fixed `mm:ss` / signed `+mm:ss` formatter with unbounded minutes, no `h:mm:ss` rollover (§6.1, §8) | Tech Lead |
| A UI need could expose an engine gap (e.g. no end-break command) | Low | Already reconciled: ending a **break** early maps to `cancel` (discard to idle); ending a **focus** early is `endFocus` (records a partial) — spec §1 ¶4 / AC-04. No engine change (spec §3) | Tech Lead |

**Accepted debt (acceptable in v1, plan to fix later):**
- **In-memory only** — quitting mid-session loses it; no `snapshot()`/`reconcile()` wiring this feature (documented non-goal N1; durability lands Month 2).
- **Fixed MVP `AppSettings` defaults** (overtime on, auto-start off, 5-min short / 15-min long break, long break every 4 focuses); `updateSettings` is not exercised (upstream finding F5). Full settings management is Month 3.
- **Ephemeral focus-duration picker** — the chosen length is not persisted; presets/persistence are Month 3.

## 12. Glossary

Domain terms are inherited from `../timer-core/CONTEXT.md` `## Glossary` (timer, session, overtime,
segment, cycle position, `awaitingNext`, snapshot). This section adds only the **surface/architecture**
terms this SAD introduces.

| Term | Meaning |
|---|---|
| `SessionController` | The `@Observable @MainActor` host that owns the `TimerEngine` value struct, calls its commands, drives the tick loop, and exposes `state` + the state-valid action set to the UI (ADR-0001). |
| `MenuBarController` | The AppKit controller owning the `NSStatusItem` + `NSPopover`; renders the always-visible title and hosts the SwiftUI popover (ADR-0003). |
| tick loop | The async `Task` that calls `engine.tick()` ~every second **while counting**, cancelled on any transition to a non-counting state — the mechanism behind the 0-wakeup NFR (ADR-0002). |
| counting state | A `TimerState` that advances with wall-clock time: `focus`, `overtime`, `breakRunning`. The complement (`idle`, `paused`, `awaitingNext`) is non-counting and drives no tick. |
| menu-bar-only agent | An `LSUIElement` / `.accessory` app: a status-item presence with no Dock icon and no main window (§3). |
| ephemeral focus-duration picker | The popover's quick-picks + custom-minutes field; the chosen length starts the next focus and is **not persisted** (spec §3). Accepts positive fractional minutes; blocks empty/zero/negative/non-numeric (AC-03). |
| state-valid action set | The subset of engine commands the popover offers for the current `TimerState` — the app-side half of the AC-04 guard, backed by the engine's silent no-op contract. |
| "Ready" title | The title shown for the two time-less states (`idle`, `awaitingNext`): a per-state glyph + "Ready", with no timer. |
