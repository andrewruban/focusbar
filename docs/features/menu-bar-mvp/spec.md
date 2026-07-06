---
status: Draft
owner: "Tech Lead"
reviewers: ["Tech Lead", "PM"]
updated_at: "2026-07-06"
feature_size: "S"
---

# Spec — menu-bar-mvp

> **Glossary:** canonical domain terms live in [`../timer-core/CONTEXT.md`](../timer-core/CONTEXT.md) `## Glossary` (timer, session, overtime, segment, cycle position, `awaitingNext`, snapshot). This feature adds no new domain terms — it is the first *surface* over those terms.
> **Reference module / docs / channels used:** `ROADMAP.md` (Month 1 / v0.1.0), `focusbar_v1_plan.md` (F1 menu bar, F2 controls, R7–R8, N2), `docs/architecture-map.md` (`MenuBarController`, thin app target, `@Observable`, injected `Clock`), `docs/features/timer-core/contracts/public-api.md` (the frozen `TimerEngine` surface).

## 1. Context

**¶1 — What we're solving.** The `timer-core` engine is a finished, headless state machine with no way to see or drive it — an Engineer cannot yet use FocusBar at all. This feature is the first user-facing surface: a macOS **menu-bar** presence that renders the current timer state as an always-visible title and lets the Engineer drive a full deep-work session from a small popover control panel. It is for the launch-target **Engineer** (software / platform / DevOps engineers running deep-work sessions), who wants the timer visible without a main window (v1 plan F1, pain #3 — "timer isn't always visible").

**¶2 — Why now.** This is **Month 1 (v0.1.0)** of the roadmap and the MVP gate: the engine is built and frozen, and nothing about the product is usable, demoable, or shippable until a surface exists over it. Everything downstream — persistence (Month 2), presets (Month 3), notifications (Month 4) — assumes a running app with a menu-bar loop already wired. This is the first clickable, tagged build.

**¶3 — The committed approach.** A **thin app** that holds the value-type engine behind an observable wrapper and drives it from a **host loop** that advances the timer at a ≤1 s cadence *only while it is counting* (no wakeups when idle, paused, or awaiting the next segment). The menu-bar title shows a per-state glyph + `mm:ss`, with **overtime as a visibly distinct signed `+mm:ss`**. A left-click popover exposes exactly the commands **valid in the current state** (so the full `focus → overtime → break → focus` loop can be driven by hand), plus an **ephemeral focus-duration picker** (quick-picks + a custom-minutes field) that both makes the MVP usable at any length and surfaces the engine's non-positive-duration guard. State is held **in memory only**; durability, settings persistence, notifications, sounds, hotkeys, and the floating widget are later features that build on this loop. The five non-focus settings are **fixed defaults** in the MVP (overtime on, auto-start off, 5-min short / 15-min long breaks, long break every 4 focuses); only the focus duration is user-chosen (the picker). Time renders as fixed `mm:ss` with **unbounded minutes** (no `h:mm:ss` rollover); overtime as signed `+mm:ss`; the two time-less states (`idle`, `awaitingNext`) show the state glyph + `Ready` with no timer.

**¶4 — Traceability & assumptions.** Derived from `ROADMAP.md` Month 1, `focusbar_v1_plan.md` F1/F2/R7–R8/N2, `docs/architecture-map.md` (thin app target + `MenuBarController` precedent, `@Observable` view models, constructor-injected `Clock`, "core imports no AppKit"), and the frozen `timer-core` public API. Assumptions recorded during the interview (medium depth; ideation + critic run inline rather than via subagents, given the S size and a frozen upstream engine):
> - **Assumption:** the popover wires the **full** engine command set contextually (not just Start/Pause/Resume/Reset), so the whole session loop is drivable in the MVP — chosen in the interview. Ending a focus early records a partial session; ending a break early discards it back to idle (the engine has no end-break command, so early-end for a break maps to cancel) — clarified.
> - **Assumption (clarified):** the MVP fixes the five non-focus `AppSettings` — overtime **on**, auto-start **off**, short break **5 min**, long break **15 min**, long break every **4** focuses; only the focus duration is user-chosen. This keeps the overtime path (AC-02) and the by-hand loop (AC-07) reachable.
> - **Assumption:** the focus-duration picker is **ephemeral** (not persisted) — full settings management is Month 3.
> - **Assumption:** the menu-bar title uses **glyph + time with a signed overtime indicator** — chosen in the interview.
> - **Assumption:** the app is a **menu-bar-only agent** (no Dock icon) for the MVP — see §8.
> - **Assumption:** in-memory only — quitting the app mid-session loses it (durability is Month 2, N1).

## 2. Goals

- An always-visible menu-bar surface that **truthfully renders the current timer state** (including a distinct overtime indicator) within a ≤ 1 s cadence.
- **Full manual drivability** of the session loop (`focus → overtime → break → focus`, plus pause/resume and early ends) from the popover, offering only the actions valid in the current state.
- A **shippable, tagged v0.1.0** — the first clickable FocusBar build a person can install and run end-to-end.

## 3. Non-goals

- **No persistence or restore** — session state is in memory; quitting loses the session (Month 2 adds durability, N1).
- **No settings or preset management** — a single ephemeral focus-duration choice, not saved; durations/presets/toggles are Month 3.
- **No notifications, sounds, global hotkeys, floating widget, today-view, or worklog** — each is a later feature that observes this loop.
- **No change to the engine** — `timer-core` is frozen; this feature only consumes its public API.

## 4. User stories

### US-01: See the timer at a glance
**As an** Engineer
**I want** the current session time and state shown in the menu bar at all times
**So that** I know where I am in a deep-work block without opening a window.

### US-02: Start a focus from the menu bar
**As an** Engineer
**I want** to pick a focus length (and optionally name the task) and start it from the popover
**So that** I can begin a deep-work block in two clicks.

### US-03: Drive the whole session by hand
**As an** Engineer
**I want** to pause, resume, end early, finish or convert overtime, and start the next segment from the popover
**So that** I can run the full focus → overtime → break → focus loop myself.

### US-04: Be stopped from starting an invalid focus
**As an** Engineer
**I want** the app to refuse a zero, negative, or empty focus length and tell me why
**So that** I never start a broken session.

### US-05: Trust that what I see is what the engine is doing
**As an** Engineer
**I want** the menu bar and popover to always match the engine's real state, with overtime clearly distinct
**So that** I can trust the timer during flow.

## 5. Acceptance criteria

<!-- Coverage-type mapping for a local, single-user, offline UI surface over a frozen engine:
     "authorization" is realised as the state-validity guard (a command not valid in the current
     state is neither offered nor actioned); "cross-context" is realised as the app's dependency on
     the engine module's state + command surface, driven by the host loop. -->

### AC-01 (US-02) — happy path
**Given** an Engineer with no session running who has chosen a positive focus length
**When** they start the focus (optionally having named the task)
**Then** a focus session begins, the menu-bar title shows the focus glyph with the time counting down, and the popover shows the controls for a running focus.

### AC-02 (US-01) — happy path (overtime visible)
**Given** an Engineer in a running focus (overtime is on by the MVP's fixed default)
**When** the remaining time reaches zero and the session carries into overtime
**Then** the menu-bar title switches to the distinct signed overtime indicator counting upward, visibly different from a normal countdown.

### AC-03 (US-04) — error (invalid input)
**Given** an Engineer composing a focus to start
**When** they try to start it with an empty, zero, negative, or non-numeric focus length (positive fractional values such as `0.1` min are accepted)
**Then** the app blocks the start, stays with no session running, and tells the Engineer in plain language that a positive focus length is required.

### AC-04 (US-03) — state-validity guard ("authorization" analogue)
**Given** an Engineer whose session is in a particular state
**When** they open the popover
**Then** it offers only the actions valid in that state — start only when nothing is running; pause and end-early while a focus runs; finish/convert only in overtime; pause while a break runs; resume only when paused; start-next only when awaiting the next segment; and a stop/discard action in every running state — where ending a **focus** early records a partial session and ending a **break** early discards it back to idle — and an action not valid for the current state is never presented nor has any effect if triggered.

### AC-05 (US-05) — domain invariant (truthful display)
**Given** an Engineer with a session in any state
**When** the engine's state advances or changes
**Then** the menu-bar title and popover reflect the engine's actual current state within one second — overtime always appears as the distinct signed indicator (never as an ordinary countdown), and a paused session shows a frozen time that does not tick down.

### AC-06 (US-05) — cross-context (engine dependency + host cadence)
**Given** the app renders and drives the session solely through the frozen engine
**When** the session is counting versus not counting
**Then** the app shows only the engine's reported state and issues only the engine's commands; while counting, the host advances the engine at a ≤ 1 s cadence; while idle, paused, or awaiting the next segment, the host schedules no advances (no needless wakeups).

### AC-07 (US-03) — happy path (loop traversal)
**Given** an Engineer whose session is in overtime, or resting while awaiting the next segment
**When** they finish overtime, convert overtime to a break, or start the next segment from the popover
**Then** the engine advances accordingly — finishing rests before the next break, converting opens the break immediately, and starting-next opens the cycle's next segment — so the full focus → overtime → break → focus loop can be completed by hand.

## 6. Non-functional requirements

| Aspect | Target | Measurement |
|---|---|---|
| Display cadence | menu-bar title reflects an engine state change within ≤ 1 s (N2) | host-drive test with an injected `Clock`; manual observation |
| Idle / paused cost | **0** scheduled host advances while idle / paused / awaiting-next; ≤ 1% CPU when not counting | unit test asserts the host loop is stopped in non-counting states; Activity Monitor spot-check |
| Popover responsiveness | popover appears within ≤ 150 ms of a status-item click | manual / Instruments spot-check |
| Drive accuracy | reported time within ≤ 1 s of true wall-clock over a full session | injected-`Clock` host-drive test |
| Stability | 0 crashes across a full manual focus → overtime → break → next loop | manual smoke run + CI build/test |

## 6.1 Security / privacy

- **Data classification:** internal / on-device only — all session state is transient and in memory; nothing is written or transmitted (N4 — no network in v1).
- **Personal data touched:** none. The optional task title is an opaque free-text string held in memory and attached to the (unpersisted) session; it is never stored or transmitted and is not treated as PII.
- **AuthZ/AuthN impact:** none — single local user, no accounts, no permission model.
- **Abuse / robustness cases** (integrity edges — no remote attacker in a sandboxed offline app):
  - Rapid or duplicate clicks (e.g. double Start) → start is valid only when nothing is running; the state-aware controls plus the engine's guard make extra clicks no-ops (no duplicate sessions).
  - An extremely large custom focus length → accepted (no product cap, consistent with the engine); the title formatter uses fixed `mm:ss` with **unbounded minutes** (e.g. `200:00`, overtime `+615:23`) — no `h:mm:ss` rollover — so large values render without overflow or crash.
  - Mac sleeps or the app is backgrounded mid-count → on the next host advance the engine self-corrects from the injected clock; because M1 is in-memory, *quitting* loses the session (documented non-goal, N1 lands in Month 2).
- **Security review:** N/A — sandboxed, offline, single local user, no accounts, no PII, no network (v1 plan §9, N4).

## 7. Metrics / KPIs

- **State-render coverage** — baseline: 0, target: 100% of the engine's states have a defined menu-bar title + popover control set, before the feature is marked done.
- **Full-loop manual demo** — baseline: 0, target: the `focus → overtime → break → next` loop is driven end-to-end from the menu bar in a single sitting, before the `v0.1.0` tag.
- **MVP ship** — baseline: none, target: a dev-signed `v0.1.0` DMG launches and runs on a clean macOS user account, by the end of Month 1.

## 8. Open questions

- [x] ~~Should the ephemeral duration picker offer a very short value (e.g. seconds) for quickly demoing overtime, or minutes only?~~ **Resolved (clarify 2026-07-06):** the custom-minutes field accepts positive **fractional** minutes (e.g. `0.1` = 6 s), so overtime and the full loop are demoable in one sitting; empty / zero / negative / non-numeric input is blocked with the AC-03 message.
- [ ] Does the MVP need a Dock-icon show/hide toggle, or is a menu-bar-only agent app (no Dock) fine for v0.1.0? Default now: menu-bar-only agent app. — owner: PM, due: before `sdd:design`
- [ ] Should right-click on the status item offer quick actions (v1 plan R8) in M1, or is the left-click popover enough? Default now: left-click popover only. — owner: Tech Lead, due: before `sdd:tasks`
