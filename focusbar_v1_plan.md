# FocusBar — Final v1 Plan

**Date:** 2026-07-03
**Status:** v1 spec — approved decisions, ready for implementation planning
**Source docs:** `reqs.txt`, `pomodoro_timer_plan.md`, `pomodoro_timer_startup_research.md`

---

## 0. Decisions locked for v1

| Decision | Choice | Rationale |
|---|---|---|
| **Scope** | Lean core loop | Fastest path to a *shippable AND differentiated* app. Floating widget is the one timeboxed stretch. |
| **Monetization** | Differentiators free, depth paid | Free tier must be a complete daily loop, or it's just another 25/5 timer. Charge for reporting/depth. |
| **Positioning** | Engineers / deep-work | Matches author's authentic examples; easy to reach (HN, r/programming); app stays general, marketing is sharp. |
| **This deliverable** | Written v1 spec only | Review this before any code. |

---

## 1. Positioning

**Working name:** FocusBar
**One-liner:** *A macOS-native focus timer for engineers that respects flow, tracks real work time, and turns sessions into a lightweight worklog.*

**Who it's for (launch target):** software / platform / DevOps engineers, tech leads, and technical founders doing deep work. The app is general-purpose; the **marketing and App Store copy** target this niche specifically. Avoid "beautiful pomodoro for everyone."

**Why it wins (the 4 validated pains it solves):**
1. Timers break flow → **overtime keeps counting** instead of hard-stopping.
2. Apps log fake 25 min, not real time → **planned vs actual vs overtime** recorded separately.
3. Timer isn't always visible → **menu bar first** (+ floating widget stretch).
4. Users want notes + export without a task manager → **one-line post-session note + Markdown copy.**

Local-first, no account, no subscription.

---

## 2. The core loop (must always stay simple)

```
Choose focus → Start timer (menu bar) → Stay visible → Continue if in flow (overtime) → Capture one-line result → Review today's worklog
```

Everything in v1 exists to make this loop reliable and frictionless. If a feature doesn't serve this loop, it's out of v1.

---

## 3. v1 scope

### 3.1 IN — committed for v1

| # | Feature | Notes |
|---|---|---|
| F1 | **Menu bar timer** | Primary UI. Shows `🍅 18:42` + state. Click → popover. Optional Dock icon. |
| F2 | **Timer engine & controls** | Start / Pause / Resume / Reset / Skip / Finish. Modes: Focus, Short Break, Long Break, Paused, Overtime. |
| F3 | **3 built-in presets** | Classic 25/5/15, Deep Work 50/10 (default), Sprint 15/3. Recovery 20/10 and a custom-preset builder are deferred; no builder in v1. |
| F4 | **Custom interval override** | Edit focus / short break / long break / sessions-before-long-break for the active preset. |
| F5 | **Focus intent before start** | Optional task name + recent tasks. Start-without-task allowed. |
| F6 | **Overtime tracking** | **Signature feature.** After timer hits 0, enter Overtime and keep counting. Distinct menu bar state. |
| F7 | **Post-session note** | Optional one-line "what did you complete?" Skippable, low-friction. |
| F8 | **Today view** | Focus time, sessions completed, pomodoros, breaks, overtime total. |
| F9 | **Daily worklog + Markdown copy** | Today's sessions as a Markdown block, one-click copy to clipboard. |
| F10 | **Native notifications** | End-of-session / end-of-break with actions (Start Break / Continue Focus / Finish). |
| F11 | **Sound alerts** | Calm session/break-complete sounds + mute. |
| F12 | **Settings** | Durations, presets, notifications, sounds, launch-at-login, show/hide Dock icon, menu bar format, reset local data. |
| F13 | **Launch at login** | Via `SMAppService`. |
| F14 | **Local-first storage** | All data on-device. Reliable, atomic writes. State restored across relaunch. |
| F15 | **Global hotkeys** | System-wide shortcuts for start/pause-resume and finish. Sensible defaults, no remap UI in v1. Rated P1 in the source plan. |
| F16 | **First-run onboarding** | One short screen: pick default preset + toggle menu bar / notifications / floating widget / launch-at-login. Skippable. |

### 3.2 STRETCH — timeboxed, first to cut if it slips

| # | Feature | Notes |
|---|---|---|
| S1 | **Floating timer widget** | Always-on-top, draggable, compact/detailed modes, opacity, remembers position, multi-display. High differentiator but fiddliest component — timebox it. If it slips, ship v1 without it and add in v1.1. |

### 3.3 OUT — explicitly not in v1 (deferred)

Distraction button/stats, macOS Focus/DnD sync, app blacklist/distraction guard, focus queue/timeboxing, flexible sequence builder, custom preset builder, Recovery preset, hard-start/warm-up mode, customizable/remappable hotkeys (basic hotkeys *are* in — see F15), voice/spoken reminders, prevent-sleep, themes & sound packs, streaks/goals, task/project/tag stats, weekly/monthly analytics, CSV/date-range export, AI features, sync, accounts, mobile app, web dashboard, team/social/gamification.

Several of these (DnD sync, app detection) also need Accessibility permission or hit App Sandbox limits — deferring is both scope and feasibility driven.

---

## 4. Monetization plan

**Model:** Free core + one-time **Pro unlock ($12.99)**. No subscription at launch. No account.

**Split principle:** the daily-habit differentiators are **free** (they create retention); the **depth/reporting layer** is **Pro** (it has direct monetary value — billable hours, reporting, review).

- **Free (all of §3.1 + S1):** menu bar timer, overtime, focus intent, post-session note, today view, daily Markdown copy, floating widget, notifications, presets, local storage.
- **Pro (v1.1+, depth layer):** weekly/monthly analytics, task/project/tag breakdowns, date-range CSV export, custom preset/sequence builder, (later) DnD sync.

**Recommendation for the v1 ship:** build the StoreKit 2 purchase scaffolding into v1, but **launch the paywall with the first depth feature in v1.1** (e.g. weekly analytics + date-range CSV). This keeps v1 focused on a strong free loop while not painting into an architectural corner. Free must never feel crippled.

---

## 5. Functional requirements (detailed)

**Timer engine (F2, F6)**
- R1. Engine drives a single active session with a state machine: `idle → focus → (overtime) → break(short|long) → focus …`, plus `paused` reachable from focus/break.
- R2. On focus reaching 0: if overtime enabled, transition to `overtime` and count *up*; else fire completion. Overtime is user-ended (Finish) or converts to break on user action.
- R3. Session records `plannedDuration`, `actualDuration`, `overtimeDuration` as **separate** values.
- R4. User setting: "count overtime as focus time" (default: yes) — affects stats aggregation only, not stored raw values.
- R5. Timer survives app relaunch, system sleep/wake: on restore, reconcile elapsed wall-clock time and land in the correct state. Never silently lose an in-progress session.
- R6. Pause preserves exact remaining time; resume continues from it.

**Menu bar (F1)**
- R7. Menu bar title shows remaining time + a state glyph/color; overtime shows a visibly distinct indicator (e.g. `+03:42`).
- R8. Left-click opens a popover with current state, task, remaining time, the cycle position (e.g. "Pomodoro 3/4 before long break"), primary controls, and today's summary. Right-click → quick actions.
- R9. Dock icon show/hide toggle (LSUIElement behavior configurable at runtime).

**Presets & intervals (F3, F4)**
- R10. Ship exactly 3 presets; Deep Work 50/10 is default. Selecting a preset sets durations; user can override durations for the session without creating a new preset.

**Focus intent & notes (F5, F7)**
- R11. Before start: optional single-line task field with autocomplete from recent tasks (local history, capped list).
- R12. After a focus session ends (or on Finish): optional one-line note prompt, skippable in one keystroke. Note attaches to that session.

**Stats & worklog (F8, F9)**
- R13. Today view aggregates: total focus time, completed sessions, pomodoro count, breaks taken, skipped breaks, total overtime.
- R14. "Copy today as Markdown" produces a worklog (time ranges, task, note) to the clipboard. Format is stable and human-readable.

**Notifications & sound (F10, F11)**
- R15. End-of-focus and end-of-break notifications carry actions matching the state (Start Break / Continue Focus / Start Next Focus / Finish).
- R16. Sounds are calm; a global mute exists; notifications respect the user's system settings.

**Settings & lifecycle (F12, F13, F14)**
- R17. Settings persist locally and apply live.
- R18. Launch-at-login via `SMAppService`, user-toggleable.
- R19. "Reset local data" wipes sessions/settings with a confirm step.

**Floating widget (S1, if shipped)**
- R20. Always-on-top, draggable, remembers position per display, compact (`🍅 18:42`) and detailed (state + time + task) modes, opacity control. Must not steal focus.

**Global hotkeys (F15)**
- R21. System-wide hotkeys for start / pause-resume and finish-session work while the app is unfocused. Ship sensible defaults; no remapping UI in v1. Register cleanly and release on quit.

**First-run onboarding (F16)**
- R22. On first launch, one short onboarding screen lets the user pick a default preset (Classic / Deep Work / Sprint) and toggle: show in menu bar, notifications, floating widget, launch at login. Skippable in one action; never shown again after completion.

---

## 6. Non-functional requirements

- N1. **Reliability first (research Problem #9):** never lose a session; atomic/transactional local writes; timer state restored correctly across relaunch, sleep, and wake. This is a launch gate, not a nice-to-have.
- N2. **Lightweight:** low idle CPU/memory; menu bar updates at 1 s cadence without waking the app unnecessarily.
- N3. **Native feel:** dark/light mode, native notifications/settings/shortcuts, no web views for core UI.
- N4. **No network by default:** the app makes no network calls in v1 (supports privacy labels + trust positioning).
- N5. **Accessibility:** menu bar and popover usable via keyboard and VoiceOver.

---

## 7. Data model (starting point)

```swift
struct FocusSession {
    let id: UUID
    let startedAt: Date
    var endedAt: Date?
    var plannedDuration: TimeInterval
    var actualDuration: TimeInterval
    var overtimeDuration: TimeInterval
    var mode: FocusMode           // focus, shortBreak, longBreak
    var taskTitle: String?
    var note: String?
    var completed: Bool
}

struct AppSettings {
    var focusDuration: TimeInterval
    var shortBreakDuration: TimeInterval
    var longBreakDuration: TimeInterval
    var sessionsBeforeLongBreak: Int
    var autoStartBreak: Bool
    var autoStartNextFocus: Bool
    var countOvertimeAsFocus: Bool
    var showDockIcon: Bool
    var launchAtLogin: Bool
    var enableNotifications: Bool
    var enableSounds: Bool
    var enableFloatingWidget: Bool
    var enableOvertimeTracking: Bool
    var selectedPresetID: UUID
}
```

Distraction/project/tag fields are intentionally omitted from v1 (deferred features).

---

## 8. Architecture

**Stack:** Swift, SwiftUI (+ AppKit where needed for menu bar & floating window), UserNotifications, Observation/Combine, **SwiftData** for persistence (fall back to SQLite only if SwiftData proves limiting).

**Modules (v1 subset of the full plan):**
- `TimerEngine` — state machine, tick, overtime, pause/resume, persistence of live state, restore-on-launch.
- `SessionStore` — CRUD + query of `FocusSession` (SwiftData).
- `SettingsStore` — `AppSettings` persistence + live application.
- `MenuBarController` — status item, title formatting, popover.
- `FloatingWidgetController` — (stretch) always-on-top NSPanel.
- `NotificationManager` — scheduling + actionable notifications.
- `HotkeyManager` — registers system-wide hotkeys for start/pause/finish (F15).
- `StatsService` — today aggregation.
- `ExportManager` — Markdown worklog for today (v1); CSV/date-range later.

Keep each module single-purpose with a clear interface, so they can be tested independently. `TimerEngine` is the highest-risk unit (state + wall-clock reconciliation) — it should be testable headlessly with injected time.

---

## 9. App Store readiness (from `reqs.txt`, applied to v1)

- App Sandbox enabled.
- No debug logs / secrets / API keys in the bundle.
- Privacy policy URL + support URL.
- Privacy labels filled (v1 collects **no** data / makes no network calls → simplest possible labels).
- App icon + Mac App Store screenshots.
- Concrete description (result-oriented, not "AI-powered productivity tool").
- Every button works; no placeholder text.
- Launch-at-login via `SMAppService` (sandbox-friendly).
- No login → no demo account needed. When Pro (v1.1) lands, ensure reviewer can test paid features.
- **Forward note (Pro/v1.1):** CSV/date-range export writes a file — under App Sandbox use `NSSavePanel` (the user-chosen location grants write access) rather than writing to arbitrary paths. v1's clipboard-only Markdown copy needs no file entitlement. Global hotkeys (F15) use a monitored-events approach that stays within the sandbox — no Accessibility permission required.

---

## 10. Validation plan (in parallel with build, per `reqs.txt`)

- V1. Landing page describing the core loop + the overtime/flow angle, with a waitlist. Aim it at engineers.
- V2. Post in the audience's channels (HN Show HN when ready, r/programming, r/macapps, relevant Discords).
- V3. TestFlight/direct beta to a handful of engineers; watch whether the **daily loop** actually gets used (retention signal), not vanity installs.
- V4. Gate: only add the Pro/paywall (v1.1) once there's evidence of repeat daily use.

---

## 11. Success criteria (v1 acceptance)

1. A user can run the full core loop end-to-end from the menu bar without opening a main window.
2. Overtime works: after the timer hits 0 it keeps counting, the state is visibly distinct, and planned/actual/overtime are stored separately.
3. Killing and relaunching the app mid-session restores the correct state and loses no session data.
4. "Copy today as Markdown" produces a correct, pasteable worklog.
5. App passes the §9 App Store checklist and installs cleanly on a clean macOS user account.
6. Idle resource use is negligible; no crashes across a full day of use.

---

## 12. Risks & mitigations

| Risk | Mitigation |
|---|---|
| Floating widget eats time (multi-display, always-on-top, click-through) | It's a *stretch*; ship v1 without it if it slips. |
| Timer/state bugs across sleep/wake erode trust | Treat `TimerEngine` reconciliation as a first-class, tested unit (N1, R5). |
| Free tier too generous → weak monetization | Depth/reporting layer (Pro) has clear standalone value; v1 free loop drives the install, v1.1 converts. |
| Crowded market | Sharp niche positioning (engineers) + the overtime/flow differentiator, not "beautiful timer." |
| Sandbox blocks a "wanted" feature late | Those features are already deferred out of v1; validate feasibility before committing them to a release. |

---

## 13. Open questions (resolve before or during implementation planning)

1. **Name check:** is "FocusBar" clear of App Store name collisions / trademark issues?
2. **Pro timing:** confirm StoreKit scaffolding in v1 with paywall in v1.1 (recommended) vs. no monetization code until later.
3. **Auto-start defaults:** should breaks/next-focus auto-start by default, or require a tap? (Affects the flow feel.)
4. **Overtime default:** ship with overtime ON by default? (Recommended yes — it's the signature behavior.)

---

## 14. Next step

This is the written v1 spec. On your approval, the natural next step is an **implementation plan** (step-by-step, still no code) starting with `TimerEngine` + persistence as the riskiest core, then menu bar UI, then the worklog/export, with the floating widget as a separately-scoped stretch.
