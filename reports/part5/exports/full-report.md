# FocusBar — Technical Report — Part 5

> **Increment:** Settings presets — render-site verification · **Status:** ready after Part 4
> **Prerequisite:** Part 4 applied · **Canonical patch:** [`../patches/part5.patch`](../patches/part5.patch)

## 1. Executive summary

Part 5 adds tests that exercise real hosted settings-window and popover view trees. It includes `ViewTreeSearch`, so it has no dependency on a future patch to compile.

## 2. Product goal & the problem

Controller tests cannot prove a SwiftUI control is present or correctly wired in a hosted macOS window. This increment verifies actual AppKit render sites.

## 3. Acceptance criteria delivered

| Criterion | Outcome | Source |
|---|---|---|
| Settings rendering | Fields, presets, toggles, errors, window behavior | `SettingsViewTests`, `SettingsWindowControllerTests` |
| Popover entry | Settings entry exercised through rendered popover | `PopoverViewTests` |
| No forward dependency | Tree helpers arrive with their consumers | `Support/ViewTreeSearch.swift` |

## 4. Architecture & key decisions

Tests walk hosted `NSView` trees rather than view-model state. The helper moves here because this is where it first has consumers.

## 5. Code — curated key sources

Start with `findAllButtons` and `findAllTextFields`, then the tests using them. The full patch is [`../diffs/code.diff`](../diffs/code.diff).

## 6. Testing / QA

Apply after Part 4 and run `make test`; `project.yml` includes the new app-bundle test files recursively.

## 7. Independent review

These tests target repeated render-site defects: controls that exist in code but are stale, missing, or ineffective in the real hosted UI.

## 8. Verification — it actually runs

The app test bundle renders the new window and popover tests. Controller/composition scenarios are delivered in Part 6.

## 9. Release status

| Step | State |
|---|---|
| Patch | Ready after Part 4 |
| Gate | `make test` |
| Delivery | Pending |

## 10. Evidence index

| Item | Evidence |
|---|---|
| Apply instructions | [`../PATCH.md`](../PATCH.md) |
| Canonical patch | [`../patches/part5.patch`](../patches/part5.patch) |
| Review diff | [`../diffs/code.diff`](../diffs/code.diff) |

## 11. Known issues & what's next

Part 6 supplies controller and composition integration coverage. It has no hidden prerequisite for this patch.
