---
status: current
mode: greenfield-bootstrap   # target foundation — not yet materialized; `implement` scaffolds it
updated_at: "2026-07-03"
reflects_commit: "a2588bf"
---

# Architecture map — FocusBar

> The **target** architecture for FocusBar v1, fixed by `survey` in greenfield-bootstrap mode.
> The C4 + module inventory describe the baseline we are about to scaffold (see
> `docs/features/_scaffold/tasks.json`); the conventions catalog is the rule set the scaffold and
> every future feature follows. Read by specify / design / data-model / implement.
>
> The authored spec `focusbar_v1_plan.md` is authoritative on **product + stack**; this map
> reconciles with it (see §Reconciliation) and never replaces it. Refresh with `survey` once the
> skeleton exists and the repo drifts past `reflects_commit`.

## Stack

- Language / runtime: **Swift** (Swift 6 mode, macOS **14.0+** minimum — required by SwiftData, the Observation framework, `SMAppService`, and Swift Testing).
- UI: **SwiftUI** for popover / settings / onboarding; **AppKit** where SwiftUI can't reach — `NSStatusItem` (menu bar), `NSPanel` (floating widget stretch). No web views for core UI (`focusbar_v1_plan.md` N3).
- System frameworks: **UserNotifications** (actionable notifications), **ServiceManagement** (`SMAppService` launch-at-login), **Observation** (`@Observable` view models), **SwiftData** (persistence).
- Persistence: **SwiftData** (`ModelContainer`, on-device store). SQLite is the documented fallback only if SwiftData proves limiting (see `docs/adr/0003-persistence-swiftdata.md`).
- Project generation: **XcodeGen** — the `.xcodeproj` is generated from a text `project.yml` and **git-ignored** (see `docs/adr/0004-project-generation-xcodegen.md`).
- Module structure: **local SPM packages for the core + a thin app target** (see `docs/adr/0002-module-structure-spm-core-thin-app.md`).
- Build / test / lint:
  - Generate project: `xcodegen generate`
  - Core logic (fast, headless): `swift test` (per SPM package)
  - Full app + UI: `xcodebuild -scheme FocusBar -destination 'platform=macOS' test`
  - Lint/format: **SwiftFormat** + **SwiftLint** (`swiftformat .`, `swiftlint`)

## C4 — target baseline

```mermaid
C4Container
    title Target containers — FocusBar v1 (greenfield baseline)
    Person(engineer, "Engineer", "Runs deep-work focus sessions from the menu bar")

    Container(menubar, "MenuBarController", "AppKit / NSStatusItem", "Status-item title + popover; primary UI")
    Container(widget, "FloatingWidgetController", "AppKit / NSPanel", "Always-on-top compact timer (stretch S1)")
    Container(engine, "TimerEngine", "Swift / FocusCore", "State machine, tick, overtime, live-state restore")
    Container(notifier, "NotificationManager", "UserNotifications", "Actionable end-of-session/break notifications")
    Container(hotkeys, "GlobalShortcutController", "Carbon hot-key service", "System-wide start/pause and finish shortcuts")
    Container(services, "Stats + Export", "Swift / FocusCore", "Today aggregation + Markdown worklog")
    ContainerDb(store, "SwiftData store", "SwiftData / SQLite-backed", "FocusSession history + AppSettings, on-device")

    Rel(engineer, menubar, "Views time, controls session")
    Rel(engineer, hotkeys, "Global start/pause/finish")
    Rel(menubar, engine, "Commands + observes state")
    Rel(widget, engine, "Observes state")
    Rel(hotkeys, engine, "Commands")
    Rel(engine, store, "Persists live + completed sessions")
    Rel(engine, notifier, "Fires on session/break end")
    Rel(services, store, "Reads sessions for today")
    Rel(menubar, services, "Shows today summary + copy Markdown")
```

## Module inventory

The core (pure, testable, no UI/SwiftData) lives in SPM packages under `Packages/`; the app target
wires them to AppKit/SwiftUI. Ports (protocols) live in `FocusCore`; adapters live in `FocusData`
and the app.

| Module | Path | Layer | Wired at | Responsibility |
|---|---|---|---|---|
| Domain models | `Packages/FocusCore/Sources/FocusCore/Model/` | domain | — | `FocusSession`, `AppSettings`, `FocusMode`, preset defs |
| `TimerEngine` | `Packages/FocusCore/Sources/FocusCore/Engine/` | app (core) | app `@main` | State machine; injected `Clock`; overtime; restore-on-launch |
| Ports | `Packages/FocusCore/Sources/FocusCore/Ports/` | ports | — | `SessionStoring`, `SettingsStoring`, `Clock`, `Notifying` protocols |
| `StatsService` | `Packages/FocusCore/Sources/FocusCore/Services/` | app (core) | app | Today aggregation (focus/overtime/pomodoros) |
| `ExportManager` | `Packages/FocusCore/Sources/FocusCore/Services/` | app (core) | app | Markdown worklog for today |
| `SessionStore` | `Packages/FocusData/Sources/FocusData/` | infra | app | SwiftData impl of `SessionStoring` |
| `SettingsStore` | `Packages/FocusData/Sources/FocusData/` | infra | app | SwiftData impl of `SettingsStoring` |
| `MenuBarController` | `App/FocusBar/MenuBar/` | ui/infra | `FocusBarApp` | `NSStatusItem`, title formatting, popover |
| `NotificationManager` | `App/FocusBar/System/` | infra | `FocusBarApp` | `Notifying` adapter over UserNotifications |
| `GlobalShortcutController` | `App/FocusBar/Shortcuts/` | app/infra | `FocusBarApp` | Global shortcuts (F15): the two combinations claimed from the system hot-key service behind `GlobalShortcutRegistering` (adapter `SystemHotKeyRegistrar`), presses interpreted by the pure `ShortcutPressInterpreter` — global-hotkeys ADR-0001/0002 |
| `WelcomePresenter` | `App/FocusBar/Onboarding/` | app/ui | `FocusBarApp` | The welcome on a first launch (F16): the pure `FirstLaunchDecision`, `WelcomeModel` over the settings owners, `WelcomeView`, `WelcomeWindowController`, and the presenter that owns when it shows and its record — first-run-onboarding ADR-0001/0003/0004 |
| `FloatingWidgetController` | `App/FocusBar/Widget/` | ui/infra | `FocusBarApp` | Stretch (S1) `NSPanel` always-on-top widget |

## Conventions (the rules a new feature must match)

- **Module wiring / DI:** `FocusCore` defines **ports** (protocols); the app composes concrete adapters
  at `@main` and injects them into `TimerEngine` / services (constructor injection). Core never imports
  AppKit/SwiftData.
- **Time:** never call `Date()` inside core logic — depend on the `Clock` port; the app injects a real
  clock, tests inject a controllable one. `TimerEngine` reconciles wall-clock elapsed on restore (R5).
- **Error handling:** typed `throws` with a per-package `enum …Error: Error`; the UI layer maps errors to
  user-facing alerts. No `fatalError` on recoverable paths; persistence writes are atomic (N1).
- **IDs:** `UUID` for `FocusSession.id` (matches `focusbar_v1_plan.md` §7).
- **Persistence / DB access:** SwiftData `@Model` types in `FocusData`; all access behind the
  `SessionStoring` / `SettingsStoring` ports. "DB as dumb storage" — no domain logic in the store.
- **Migrations:** SwiftData **`VersionedSchema` + `SchemaMigrationPlan`** (there is no external migration
  tool). The initial schema is `SchemaV1`; future model changes add a `SchemaVN` + a migration stage.
  This is the convention `data-model` detects and extends.
- **Tests:** **Swift Testing** (`@Test`, `#expect`) for core-logic unit tests, co-located per package
  (`Packages/FocusCore/Tests/FocusCoreTests/`). `TimerEngine` is tested headlessly with an injected clock.
  XCTest/XCUITest reserved for app-level UI tests.
- **Inter-module communication:** direct Swift calls through ports; UI observes core via `@Observable`.
  No event bus in v1.
- **UI / styling:** native SwiftUI + system materials, dark/light + VoiceOver (N3, N5). See §Frontend.

## Datastores

| Store | Engine | Accessed via | Notes |
|---|---|---|---|
| App data | SwiftData (SQLite-backed, on-device) | `SessionStoring` / `SettingsStoring` ports (impl in `FocusData`) | `FocusSession` history + `AppSettings`. Atomic writes, restored across relaunch (N1, R5). No network (N4). |

## Frontend / UI foundation

This is a native macOS desktop app; the "design system" is Apple's, not a component library. New UI
composes SwiftUI + AppKit primitives — do not introduce a third-party UI kit or web view (N3).

- **Component library / design system:** **SwiftUI + AppKit** with system materials/SF Symbols. No 3rd-party kit.
- **Design tokens:** system semantic colors + Dynamic Type; respect light/dark automatically. A small
  `Theme`/spacing constants file may hold shared paddings/glyphs — `App/FocusBar/UI/` (to be created).
- **Styling approach:** idiomatic SwiftUI view modifiers; AppKit only for menu-bar/panel plumbing.
- **Shared primitives:** the menu-bar popover, the settings form, and the onboarding screen share a
  common SwiftUI style; the **popover** (`MenuBarController` content) is the reference layout.
- **State / data-fetching:** `@Observable` view models reading `TimerEngine` + `StatsService`; no server.
- **Closest UI precedent:** a new screen looks like the **settings form** (`App/FocusBar/Settings/`,
  once scaffolded); a new menu-bar surface looks like the **popover**.

## Where things live / closest precedents

- New **core logic / a service** → `Packages/FocusCore/…`, behind a port; modelled on `TimerEngine` +
  its `Clock` injection. Ships with Swift Testing unit tests.
- New **persistence** → a `@Model` + a port impl in `Packages/FocusData/…`, modelled on `SessionStore`.
- New **menu-bar / popover UI** → `App/FocusBar/MenuBar/`, composed from SwiftUI, modelled on the popover.
- New **system integration** (notifications, login item) → `App/FocusBar/System/` as a port
  adapter, modelled on `NotificationManager`. The global shortcuts are the exception, kept together
  in `App/FocusBar/Shortcuts/` with their port, adapters and pure rules (global-hotkeys SAD §5).
- The **welcome** keeps its rule, model, view, window and presenter together in
  `App/FocusBar/Onboarding/` (first-run-onboarding SAD §5); it changes settings only through the
  owners the settings window uses.

## Constraints & known tech-debt

- **macOS 14.0+ pin** — SwiftData / Observation / Swift Testing / `SMAppService` all require it; excludes
  older macOS. Accepted for v1.
- **App Sandbox on** (`focusbar_v1_plan.md` §9): global shortcuts (F15) claim their two combinations from
  the system hot-key service, which needs no permission — never a key-event monitor or event tap, which
  would see every key (`KeyPrivacyTests` fails on one; global-hotkeys ADR-0001); any future file export
  must go through `NSSavePanel`. No arbitrary paths.
- **No network by default** (N4) — no analytics/telemetry code in v1; keeps privacy labels trivial.
- **`.xcodeproj` is generated** (XcodeGen) and git-ignored — never hand-edit it; change `project.yml`.
- **Floating widget (S1) is a stretch** — scoped as an isolated module so it can be cut without touching
  the core loop.
- **StoreKit / Pro** intentionally **out of v1** — no paywall code now; v1.1 adds it (plan §4).

## Reconciliation with the authored spec

`focusbar_v1_plan.md` is the authoritative product + stack spec and is **not** modified. This map adopts
its stack (§8), module list (§8), and data model (§7) verbatim, and adds only the *foundation-level*
engineering decisions the spec left open — resolved with the author in this survey session and recorded
as ADRs:

- **SPM core packages + thin app** (spec said "single-purpose modules, testable independently" without
  fixing the boundary) → `docs/adr/0002`.
- **XcodeGen-generated project** (spec didn't specify project management) → `docs/adr/0004`.
- **Swift Testing** as the core test framework (spec said "testable headlessly" without a framework).
- **SwiftData `VersionedSchema` migrations** as the migration convention (spec named SwiftData but not
  the migration approach) → `docs/adr/0003`.

No drift: the map is a strict superset of the spec's architecture.
