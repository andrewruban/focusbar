# Code Patch — Part 9

> **Version:** none (gate repair after `v0.4.0`) · **Range:** `HEAD^..HEAD` · **Predecessor:** `part8`
> This part's code changes, archived as a raw diff alongside this file.

The patch is **not inlined here** — at 204 lines it would drown the document. It lives at
[`diffs/code.diff`](diffs/code.diff); this file is the map to it.

## How to (re)generate

```bash
./scripts/reports/create-part-report.sh 9
```

The part maps exactly one committed development step. Re-running is rejected once the folder exists.

## What changed, per area

> Auto-filled at scaffold time from `git diff --shortstat`. Fill the last column.
> **Source total: 3 files changed, 105 insertions(+), 22 deletions(-).** The canonical patch also
> changes the comment header of `scripts/check-test-run.sh` (+4 / −2); `code.diff` is scoped to the
> four areas below and so does not show it. The patch itself does.

| Area | Files | Lines | What it is |
|---|---:|---:|---|
| `Packages/FocusCore` | 0 | +0 / −0 | untouched |
| `Packages/FocusData` | 0 | +0 / −0 | untouched |
| `App/FocusBar` | 0 | +0 / −0 | untouched |
| `App/FocusBarTests` | 3 | +105 / −22 | `HostedToggleBridging` (the probe) in `Support/ViewTreeSearch.swift`; four tests in `SettingsViewTests.swift` and `CompositionPersistenceTests.swift` take their button count from it; one gains an enabling condition |
| `project.yml, Makefile` | 0 | +0 / −0 | untouched |

## Notable hunks

1. **`App/FocusBarTests/Support/ViewTreeSearch.swift`, `HostedToggleBridging`**: the whole fix in
   one type. Read its comment first: it records what a hosted `Toggle` leaves in the AppKit tree on
   macOS 27.2.1, which styles still bridge, and why the accessibility tree is no way around it.
2. **`App/FocusBarTests/SettingsViewTests.swift`, `toggleRealHostedCheckboxesReflectTheirOwnValues`**:
   the `.enabled` condition, and the comment that says what is left unproven on a host where the
   test is skipped.
3. **`App/FocusBarTests/CompositionPersistenceTests.swift`,
   `wiredSettingsWindowReadsTheRealEnrichmentStore`**: the one test that keeps running everywhere
   but asserts less on a host without checkboxes. Its comment names the mutation the weaker half
   would let through.
4. **`scripts/check-test-run.sh`, the header** (in the patch, not in `code.diff`): what the CI
   runner has shown about the crash-restart check, and what it has not.

## What the diff does *not* show

- **`.github/workflows/ci.yml`.** PR #9 also moved both CI jobs to the `macos-26` runner. The
  sequence has never carried that file, so it is in neither the patch nor the diff.
- **`docs/features/settings-presets/sad.md` §11**, where the debt this fix leaves is recorded.
- **The four failures themselves.** The diff shows counts becoming computed; the failing numbers
  are in the report's §6.
