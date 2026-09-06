# FocusBar — Technical Report — Part 6

> **Increment:** Settings presets — controller and composition verification · **Status:** ready after Part 5
> **Prerequisite:** Part 5 applied · **Canonical patch:** [`../patches/part6.patch`](../patches/part6.patch)

## 1. Executive summary

Part 6 adds the largest controller and composition integration extensions: frozen running-segment settings and one physical production store container.

## 2. Product goal & the problem

Settings must apply only at a safe segment boundary, while both stores must reopen the same physical container. These cross-boundary properties need integration tests.

## 3. Acceptance criteria delivered

| Criterion | Outcome | Source |
|---|---|---|
| Frozen rhythm | Active segments retain latched values | `SessionControllerTests` |
| Live next segment | New settings affect next eligible segment | `SessionControllerTests` |
| One container | Both stores round-trip through launch wiring | `CompositionPersistenceTests` |

## 4. Architecture & key decisions

Tests call `AppComposition.resolveLaunchStores` rather than scan source text, constraining actual one-container behavior.

## 5. Code — curated key sources

Read `launchProductionStoreWiringSharesOnePhysicalContainer` and the frozen-rhythm scenarios. Full code is [`../diffs/code.diff`](../diffs/code.diff).

## 6. Testing / QA

Apply after Part 5 and run `make test`. The extended suites use only production and test support already present.

## 7. Independent review

The composition assertion is behavioral: it writes through both stores and reopens a single URL from independent instances.

## 8. Verification — it actually runs

The full gate executes the extended app bundle. Remaining unit, restore, and benchmark tests belong to Part 7.

## 9. Release status

| Step | State |
|---|---|
| Patch | Ready after Part 5 |
| Gate | `make test` |
| Delivery | Pending |

## 10. Evidence index

| Item | Evidence |
|---|---|
| Apply instructions | [`../PATCH.md`](../PATCH.md) |
| Canonical patch | [`../patches/part6.patch`](../patches/part6.patch) |
| Review diff | [`../diffs/code.diff`](../diffs/code.diff) |

## 11. Known issues & what's next

Part 7 completes focused validation, restoration, persistence, degraded-store, and latency coverage.
