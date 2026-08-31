# Code Patch — Part 6 (chunk 4 of 5: the two largest existing-suite extensions)

> **Version:** `v0.3.0` — Settings presets · **Range:** `ff2bb85..8b3a98c` (branch `sdd/settings-presets`, merged `6090722`)
> This is **one of five sized code chunks** for `v0.3.0` — the narrative report lives at
> [`../part3/exports/full-report.md`](../part3/exports/full-report.md) (its header indexes all
> five). This chunk: the two pre-existing test files (from Part 2) that grew the most to cover this
> feature — `SessionControllerTests.swift` and `CompositionPersistenceTests.swift`.

The patch is **not inlined here**. It lives at [`diffs/code.diff`](diffs/code.diff) (2 040 lines,
~20 A4 pages); this file is the map to it.

## How to (re)generate

```bash
git diff ff2bb85..8b3a98c -- \
  App/FocusBarTests/SessionControllerTests.swift \
  App/FocusBarTests/CompositionPersistenceTests.swift > reports/part6/diffs/code.diff
```

## What changed, per file

| File | Lines | What it is |
|---|---:|---|
| `App/FocusBarTests/SessionControllerTests.swift` | +1 095 | Coverage for the AC-06/AC-07 frozen-group latch and the auto-start-reads-live exception added to `SessionController.swift` (part 4) — the running-segment freeze proven at the controller level, not just asserted in the spec. |
| `App/FocusBarTests/CompositionPersistenceTests.swift` | +884 | `launchProductionStoreWiringSharesOnePhysicalContainer` — the behavioral AC-12 replacement (narrative §5.9/§7): opens the real production entry point (`AppComposition.resolveLaunchStores`, part 4) against a scratch on-disk file and proves both stores round-trip through one physical container. Plus sibling coverage proving the same function threads `storeIsDurable`/`settingsStore` correctly (review round 15). |
| **Total** | **+1 975 / −4** | |

## Notable hunks

- **`CompositionPersistenceTests.swift`'s `launchProductionStoreWiringSharesOnePhysicalContainer`**
  — read this test's own doc comment in full (quoted in the narrative report's §5.9): it explains
  why a BEHAVIORAL check (does the write actually round-trip through one file?) cannot be defeated
  by the same syntactic bypasses (type inference, `typealias` aliasing) that defeated the retired
  shell-script guard across eight rounds.
- **`SessionControllerTests.swift`** — the largest single test-file growth in this feature outside
  `SettingsViewTests.swift` (part 5). Worth reading for how a frozen-engine constraint (AC-06/AC-07)
  gets proven entirely at the app layer, since `public-api.md`'s engine contract itself is untouched.

## What the diff does *not* show

- **Deleted-then-rewritten work** — see `docs/features/settings-presets/_review/`.
- **The other four chunks of this feature** — see `../part3/exports/full-report.md`'s header.
