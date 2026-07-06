# Epic — menu-bar-mvp

> **Spec:** [spec.md](../spec.md) · **Design:** [sad.md](../sad.md) · **ADRs:** [adr/](../adr/) · **Engine contract:** [timer-core public-api.md](../../timer-core/contracts/public-api.md)
> No `data-model.md` / `openapi.yaml` — state is in-memory only and the app consumes the frozen `FocusCore.TimerEngine` unchanged (spec §3, sad §6 note).

## Goal

Ship the first user-facing surface over the frozen `timer-core` engine: a macOS menu-bar presence that truthfully renders the current timer state (glyph + `mm:ss`, overtime as a distinct signed `+mm:ss`) within ≤ 1 s and a left-click popover that offers only the state-valid commands plus an ephemeral focus-duration picker — enough to drive a full `focus → overtime → break → focus` loop by hand (spec §2). This is the Month-1 MVP gate: the first clickable, tagged `v0.1.0` build.

## Scope

- **In:** the new `App/FocusBar/` target — composition root + `SystemClock` (wiring), `SessionController` engine host + tick loop + action set (app), `MenuBarController` + `TitleFormatter` + popover views + picker (ui), host-drive integration tests (tests).
- **Out:** any change to `FocusCore` (frozen, spec §3); persistence / restore (Month 2, N1); settings & preset management beyond the ephemeral focus pick (Month 3); notifications, sounds, hotkeys, floating widget (later features).

## Task map

```mermaid
flowchart LR
    T1[T1 wiring: app scaffold] --> T2[T2 app: SessionController]
    T1 --> T6[T6 ui: MenuBarController]
    T2 --> T3[T3 app: tick loop]
    T2 --> T4[T4 app: action set]
    T2 --> T5[T5 ui: TitleFormatter]
    T2 --> T7[T7 ui: FocusPicker]
    T5 --> T6
    T4 --> T8[T8 ui: PopoverView]
    T7 --> T8
    T3 --> T9[T9 wiring: compose loop]
    T6 --> T9
    T8 --> T9
    T3 --> T10[T10 tests: host-drive]
    T4 --> T10
    T5 --> T10
```

Parallel branches: after **T2**, the tick loop / action set / title formatter / picker fan out (T3·T4·T5·T7); **T5→T6** (menu bar) and **T4·T7→T8** (popover) run as two independent UI branches; **T10** (tests) starts as soon as T3·T4·T5 land, in parallel with the T6/T8 UI wiring toward **T9**.

## Tasks

See [tracker.md](./tracker.md) for status. Machine contract: [tasks.json](../tasks.json).

| # | Task | Layer | Blocked by | DoD (short) |
|---|---|---|---|---|
| T1 | Scaffold the FocusBar app target + composition root | wiring | — | `xcodebuild -scheme FocusBar` builds; launches as menu-bar-only agent |
| T2 | SessionController: host engine, expose state, build AppSettings | app | T1 | `start` → `.focus`; state re-read; unit test with injected Clock |
| T3 | Tick loop gated on counting states | app | T2 | Task started on counting, cancelled on non-counting; frozen when paused |
| T4 | State-valid action set derivation | app | T2 | exact valid command set per `TimerState`; end-early focus→endFocus, break→cancel |
| T5 | TitleFormatter: state → attributed title | ui | T2 | glyph + `mm:ss` / signed `+mm:ss` / "Ready"; unbounded minutes |
| T6 | MenuBarController: NSStatusItem + NSPopover host | ui | T1, T5 | status item shows bound title; button toggles hosted popover |
| T7 | FocusPickerView: ephemeral picker + input guard | ui | T2 | blocks empty/zero/neg/non-numeric w/ AC-03 message; accepts `0.1` |
| T8 | PopoverView + ControlsView: valid controls, wire commands | ui | T4, T7 | renders only the valid set; buttons call controller commands |
| T9 | Wire menu bar + popover into the composition root | wiring | T3, T6, T8 | full `focus→overtime→break→next` loop drivable end-to-end |
| T10 | Host-drive integration tests with an injected Clock | tests | T3, T4, T5 | ≤1s cadence, overtime indicator, 0 wakeups non-counting, drive accuracy |

## Risks / Hard rules

- **Hard rule (sad §2 / §4 / ADR-0001):** all `TimerEngine` + UI access is confined to `@MainActor` on `SessionController` — the contract's one-actor rule. No off-main engine work; no `Date()` in logic (only the injected `Clock`).
- **Hard rule (spec §6 NFR / ADR-0002):** **0** scheduled host advances while idle / paused / awaiting-next — no live `Task` retained when not counting. T3 owns this; T10 verifies it.
- **Hard rule (spec §3):** `FocusCore` is frozen — no task edits it. End-early of a **break** maps to `cancel` (discard to idle); of a **focus** to `endFocus` (partial) — the engine has no end-break command (sad §11).
- **Title robustness (spec §6.1 / §8):** monospaced-digit fixed `mm:ss` with unbounded minutes and signed `+mm:ss` — no `h:mm:ss` rollover, no overflow on very large values (T5).
- **First-packaging risk (sad §11, Medium):** `project.yml` (XcodeGen) + the `.accessory`/`LSUIElement` plist are stood up in T1 and never hand-edited; the dev-signed `v0.1.0` DMG that "launches on a clean macOS account" (§7 KPI) is exercised at `/sdd:ship`, building on T1's config.
