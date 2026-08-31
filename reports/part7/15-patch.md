# Code Patch — Part 7 (chunk 5 of 5: the remaining test files)

> **Version:** `v0.3.0` — Settings presets · **Range:** `ff2bb85..8b3a98c` (branch `sdd/settings-presets`, merged `6090722`)
> This is **one of five sized code chunks** for `v0.3.0` — the narrative report lives at
> [`../part3/exports/full-report.md`](../part3/exports/full-report.md) (its header indexes all
> five). This chunk: the twelve smaller test files not already covered by parts 5 or 6 — unit
> tests, validation tests, and the remaining smaller extensions to Part 2's suites.

The patch is **not inlined here**. It lives at [`diffs/code.diff`](diffs/code.diff) (1 703 lines,
~17 A4 pages); this file is the map to it.

## How to (re)generate

```bash
git diff ff2bb85..8b3a98c -- \
  App/FocusBarTests/SessionPersistenceCoordinatorTests.swift \
  App/FocusBarTests/RhythmValidationTests.swift \
  App/FocusBarTests/SessionPersistenceNoticeTests.swift \
  App/FocusBarTests/RestoreLatencyTests.swift \
  App/FocusBarTests/SettingsRestoreMatrixTests.swift \
  App/FocusBarTests/SettingsControllerTests.swift \
  App/FocusBarTests/PresetsTests.swift \
  App/FocusBarTests/CompositionDegradedStoreTests.swift \
  App/FocusBarTests/Support/ViewTreeSearch.swift \
  App/FocusBarTests/FocusPickerTests.swift \
  App/FocusBarTests/Support/StoreContainers.swift \
  App/FocusBarTests/SessionPersistenceHistoryRoundTripTests.swift > reports/part7/diffs/code.diff
```

## What changed, per file

| File | Lines | What it is |
|---|---:|---|
| `SessionPersistenceCoordinatorTests.swift` | +580 | Broader coordinator coverage beyond the AC-12 test in part 6 — the settings write/load paths, `consecutiveSettingsWriteFailures`, notice priority ordering. |
| `RhythmValidationTests.swift` | 205 (new) | The AC-03/AC-04 validator's floor/overflow/non-whole-number message matrix — 8 review rounds' worth of edge cases (R8-6 through R11-3). |
| `SessionPersistenceNoticeTests.swift` | +161 | Coverage for the four new settings-scoped `PendingNotice` cases and their `isDurable` distinction (review round 17, stage-2). |
| `RestoreLatencyTests.swift` | +149 | The two new NFR benchmarks: launch-to-correct-state including store open (35 ms measured), and the `SchemaV1→SchemaV2` upgrade (123 ms measured). |
| `SettingsRestoreMatrixTests.swift` | 109 (new) | AC-09: which stored values a session restored across a rhythm change discloses as different — and confirms auto-start is never listed among them. |
| `SettingsControllerTests.swift` | 101 (new) | The staging seam — `selectPreset`, the six staged setters, `commitOnClose`'s unconditional fire. |
| `PresetsTests.swift` | 66 (new) | The three preset templates' exact numbers, and `ActiveRhythm`'s derived-not-stored comparison (AC-05). |
| `CompositionDegradedStoreTests.swift` | +43 | Settings behaviour when the store itself is non-durable (`isStoreDurable` gating, review round 3 H14). |
| `Support/ViewTreeSearch.swift` | 34 (new) | The shared `NSView`-tree-walking helper parts 5's render-site suites depend on. |
| `FocusPickerTests.swift` | +33 | Coverage for the pre-start duration override's interaction with the stored rhythm (AC-08). |
| `Support/StoreContainers.swift` | +6 | Test-harness support for the two-store (`SessionStoring` + `SettingsStoring`) composition. |
| `SessionPersistenceHistoryRoundTripTests.swift` | +2 | Minor round-trip assertion touch-up. |
| **Total** | **+1 474 / −15** (1 489 net) | |

## Notable hunks

- **`RhythmValidationTests.swift`** — read alongside `RhythmValidation.swift` (part 3, §5.5 of the
  narrative): four consecutive rounds (8–11) each fixed the case the previous round targeted while
  breaking a neighbour, visible test-by-test in this file's structure.
- **`RestoreLatencyTests.swift`**'s two new benchmarks are the source of the narrative's §6 NFR
  numbers — read them if you want the measurement methodology, not just the resulting figures.

## What the diff does *not* show

- **Deleted-then-rewritten work** — see `docs/features/settings-presets/_review/`.
- **The other four chunks of this feature** — see `../part3/exports/full-report.md`'s header.
