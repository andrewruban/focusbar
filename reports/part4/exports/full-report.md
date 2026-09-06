# FocusBar — Technical Report — Part 4

> **Increment:** Settings presets — production integration · **Status:** ready to send after Part 3
> **Prerequisite:** Part 3 applied · **Canonical patch:** [`../patches/part4.patch`](../patches/part4.patch)

## 1. Executive summary

Part 4 turns Part 3's settings types, store, and window UI into a running application feature. It wires one physical SwiftData container, loads settings at launch, commits changes on close, and exposes the settings window through the menu bar and popover.

## 2. Product goal & the problem

Without this increment, Part 3 compiles but is not reachable from the running app. This patch supplies the production composition boundary while retaining the coordinator as the only durable-write path.

## 3. Acceptance criteria delivered

| Criterion | Outcome | Source |
|---|---|---|
| Reachable UI | Menu and popover open one settings window | `FocusBarApp`, `MenuBarController`, `PopoverView` |
| One durable path | Both stores use one composition root | `resolveLaunchStores` |
| Runtime settings | Load at launch; commit updates controller | `SessionPersistenceCoordinator` |

## 4. Architecture & key decisions

`AppComposition` owns construction, `SessionPersistenceCoordinator` owns durable writes, and `SessionController` owns next-segment freeze behavior. The frozen `FocusCore` API remains untouched.

## 5. Code — curated key sources

Read `AppComposition.resolveLaunchStores` and `SessionPersistenceCoordinator.loadSettingsAtLaunch` / `commitSettings`. The complete source is [`../diffs/code.diff`](../diffs/code.diff).

## 6. Testing / QA

Apply after Part 3 and run `make app-build`.

## 7. Independent review

The patch preserves the no-second-coordinator, no-second-container, and no-bypass-write-path constraints.

## 8. Verification — it actually runs

The build gate verifies production composition. Manual settings-window behavior is not claimed by
this increment.

## 9. Release status

| Step | State |
|---|---|
| Patch | Ready to send |
| Prerequisite | Part 3 already sent |
| Gate | `make app-build` after application |

## 10. Evidence index

| Item | Evidence |
|---|---|
| Apply instructions | [`../PATCH.md`](../PATCH.md) |
| Canonical patch | [`../patches/part4.patch`](../patches/part4.patch) |
| Review diff | [`../diffs/code.diff`](../diffs/code.diff) |

## 11. Known issues & what's next

Manual settings-window behavior remains outside this increment's declared build gate.
