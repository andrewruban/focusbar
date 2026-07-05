---
id: T4
title: "Add the controllable test Clock stub and value builders"
layer: "tests"
deps: ["T3"]
acs: ["AC-11"]
files_hint:
  - "Packages/FocusCore/Tests/FocusCoreTests/Support/TestClock.swift"
  - "Packages/FocusCore/Tests/FocusCoreTests/Support/Builders.swift"
  - "Packages/FocusCore/Sources/FocusCore/Ports/Clock.swift"
owner: "Lib owner (FocusCore)"
estimate: "S"
status: "todo"
---

# T4 — Add the controllable test Clock stub and value builders

## Why

Derives from [data-model §Test fixtures](../data-model.md) and the [architecture-map §Conventions](../../../architecture-map.md) ("`TimerEngine` is tested headlessly with an injected clock"). This is the shared test infrastructure every engine task (T5–T12) builds its tests on.

## What

- **Confirm/author `Ports/Clock.swift`** — the `Clock` protocol (`var now: Instant { get }`, `Sendable`) and the `Instant` type. It is expected to exist from the foundation scaffold; if it is a stub, author it here per [public-api §1.9](../contracts/public-api.md).
- **`Support/TestClock.swift`** — a controllable `Clock` whose `now` can be advanced **and reversed** deterministically (for the AC-11 backward-clock property).
- **`Support/Builders.swift`** — `makeSettings(...)`, `makeSnapshot(...)` (incl. invalid + future-timestamp variants for the AC-14/AC-11 cases), `makeFocusSession(...)` (`title` seeded `"deep-work block"`, non-PII).

## Definition of Done

- [ ] A self-test drives `TestClock` forward and backward and `#expect`s the reported `now` moves as set.
- [ ] Builders compile and produce the T1/T2/T3 value types with sensible defaults + overrides.
- [ ] SwiftFormat + SwiftLint clean.

## Notes

- Test-only code (except `Ports/Clock.swift`); no production engine logic here.
- Keep `Instant` a wall-clock type (must survive relaunch) — do not use a monotonic clock.
