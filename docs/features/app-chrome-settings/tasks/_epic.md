# Epic — app-chrome-settings

> **Spec:** [spec.md](../spec.md) · **Design:** [sad.md](../sad.md) · **Data model:** skipped — no
> schema change (SAD §6, flags) · **API:** skipped — no external interface; the new ports are
> in-process (SAD §5) · **Test plan:** [test-plan.md](../test-plan.md) · **ADRs:** [adr/](../adr/)

## Goal

Ship the App section of the settings window — open at login showing macOS's own state, a Dock icon
switch, three menu-bar formats that keep overtime distinct and say the same to VoiceOver — and a
reset that returns FocusBar to a first launch without a relaunch, cannot run underneath a session
and is all-or-nothing (spec §2).

## Scope

- **In:** `Packages/FocusData` (the reset port and `LocalDataStore`), `App/FocusBar/AppChrome/`,
  `TitleFormatter` and `MenuBarController`, the start latch in `SessionController`, the coordinator's
  reset support, the first-launch resets of the live models, one settings section, the user guide.
- **Out:** hiding the menu-bar item, custom formats, partial reset, undo, secure erasure, and
  `Packages/FocusCore`, which is not touched (spec §3).

## Task map

```mermaid
flowchart LR
    T1["T1 infra"]
    T2["T2 domain"]
    T3["T3 infra"]
    T4["T4 infra"]
    T5["T5 infra"]
    T6["T6 app"]
    T7["T7 app"]
    T8["T8 app"]
    T9["T9 app"]
    T10["T10 app"]
    T11["T11 app"]
    T12["T12 ui"]
    T13["T13 tests"]
    T14["T14 docs"]
    T2 --> T3
    T2 --> T6
    T3 --> T6
    T5 --> T6
    T3 --> T7
    T4 --> T7
    T5 --> T7
    T1 --> T9
    T8 --> T9
    T3 --> T10
    T3 --> T11
    T4 --> T11
    T7 --> T11
    T9 --> T11
    T10 --> T11
    T6 --> T12
    T7 --> T12
    T11 --> T12
    T12 --> T13
    T13 --> T14
```

Parallel starts: T1, T2, T4, T5 and T8 have no dependencies. T9 changes the coordinator's
initialiser and every construction site in one commit (compile-coupled, its own lane).
