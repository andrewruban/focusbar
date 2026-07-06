---
status: Draft
owner: "Tech Lead"
reviewers: ["Tech Lead", "PM"]
updated_at: "2026-07-06"
feature_size: "S"
target_surfaces: []  # filled in §4 — subset of: backend-service | web-frontend | mobile-app | desktop-app | cli | worker | library-sdk. Read (never re-derived) by api/sequences/tasks/plan-tests/review → _shared/surfaces.md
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

## 4. Solution strategy

## 5. Building block view

## 6. Runtime view

## 7. Deployment view

## 8. Crosscutting concepts

## 9. Architecture decisions

## 10. Quality requirements

## 11. Risks and technical debt

## 12. Glossary
