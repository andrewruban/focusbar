# FocusBar — Technical Report — Part 9

> **Milestone:** none — a gate repair on `main` after `v0.4.0` · **Status:** merged to `main` via PR #9 at `b9ed59d` (2026-12-17); no tag, no version change (see §9)
> **Feature:** `gate-fix` (no SDD feature folder) · **Size:** XS · **Surface:** test code and the gate script; no production code
> **Head:** `c099196` — the fix's source as one committed step, squashed from PR #9 (`3da4fcc`, `8da9f4b`)
> onto `90262f6` · **Feature range:** `HEAD^..HEAD`
> This single file **is** this part's report — narrative + the curated key source code inline. Parts
> are numbered per shipped feature/release, not keyed to calendar time — see
> `docs/conventions/part-reports.md`.

---

## 1. Executive summary

The gate (`make vet && make test`) was red on the development machine. Nothing in the product was
broken: four app-bundle tests counted `NSButton`s in a hosted settings form with a literal that
included the form's checkboxes, and on macOS 27.2.1 (Xcode 26.6) SwiftUI no longer renders a
checkbox `Toggle` as an `NSButton`. The counts were right on the hosts the suite had run on until
then and wrong on this one.

This part makes those four tests exact on both kinds of host. A probe, `HostedToggleBridging`,
measures what this host renders, and the tests take their expected count from it instead of from a
literal. The one test that reads a checkbox's state runs only where there is a checkbox to read.
No production code changes.

**How it's proven** (both runs made for this report, same machine, 2026-12-18):

| Tree | FocusCore | FocusData | App bundle | `make vet && make test` |
|---|---|---|---|---|
| Before — `90262f6` | 89 passed | 63 passed | 515 tests: 511 passed, **4 failed**, 0 skipped | exit 2 |
| After — `c099196` | 89 passed | 63 passed | 515 tests: 514 passed, 0 failed, **1 skipped** | exit 0, no test-host restart |

On CI, run 50102370550 (2026-12-17, the `macos-26` runner, at `3da4fcc`) finished with both jobs
successful.

**What it costs.** On a host that does not bridge checkboxes, nothing proves that a rendered
toggle shows its own value: the test that did is skipped there, and a second test asserts only
half of what it did. That proof now exists in CI only (§11).

---

## 2. Product goal & the problem

`make test` is this project's gate, and the rule is that nothing ships on a red gate. With the gate
red for a reason unrelated to any change, every later step would either be blocked or would have
to argue that its own failures were "the known four" — which is how a real failure gets waved
through. The repair had to land before the next feature could be gated at all.

The gate was red in two places, with two different causes:

- **On the development machine**, four tests failed on a button count (§1).
- **In CI**, both jobs ran on the `macos-15` runner, whose default Xcode 16.4 rejected
  `NotificationManager.swift` with Sendable errors against UserNotifications, so the app target
  never built. That was fixed by moving both jobs to `macos-26` in `.github/workflows/ci.yml`.
  **That file is not in this part's patch**: the sequence has never carried `ci.yml` (§9).

**The committed approach:** fix the tests, not the product, and do not weaken them. Host one
`Toggle`, count the `NSButton`s, and derive every expected count from the answer. Two simpler
shapes would have turned the gate green as well, and the code avoids both:

- A looser assertion ("at least three buttons") would stop noticing an extra or a missing control.
  The exact count is what keeps a positional index from reading the wrong one; an earlier review
  round had tightened one of these counts from `>= 3` for that reason, and its comment is still
  there.
- A branch on the OS version would tie the tests to a number someone has to keep correct. The
  behaviour belongs to the SwiftUI the host runs, so it is measured from that.

**The constraint that shaped it:** rendering the toggles through an `NSViewRepresentable` checkbox
would make them readable on every host, but that is a change to the product's settings form. It was
not made inside a gate repair; it is recorded as the exit for the debt in §11.

---

## 3. Feature overview — acceptance criteria delivered

This part has no acceptance criteria of its own: it adds no behaviour. What it restores is four
existing tests, each of which guards a criterion of an earlier feature.

| Test | Guards | Outcome | Where |
|------|--------|---------|-------|
| `presetActionRealHostedButtonClickAdoptsThePreset` | settings-presets AC-01/AC-05 | Runs on both kinds of host. Expects 3 preset buttons plus the 2 rhythm checkboxes where they bridge | `App/FocusBarTests/SettingsViewTests.swift` |
| `toggleRealHostedCheckboxesReflectTheirOwnValues` | settings-presets AC-01/AC-07 | **Enabled only where a checkbox is an `NSButton`.** Skipped on the development machine | `App/FocusBarTests/SettingsViewTests.swift` |
| `hostedRemovalButtonRemovesExactlyThatEntry` | session-flow AC-05 | Runs on both. Expects 9 buttons where checkboxes bridge, 6 where they do not | `App/FocusBarTests/SettingsViewTests.swift` |
| `wiredSettingsWindowReadsTheRealEnrichmentStore` | session-flow AC-05/AC-11 | Runs on both. The history half is asserted everywhere; **the mute half only where checkboxes bridge** | `App/FocusBarTests/CompositionPersistenceTests.swift` |

---

## 4. Architecture & key decisions

No ADR was written; the change is confined to test support code. The decisions, by consequence:

- **The host is measured once per test process, by rendering.** `HostedToggleBridging` hosts a
  single `Toggle` in an off-screen window and counts its `NSButton`s. No OS version appears
  anywhere, so a future macOS that bridges checkboxes again needs no edit.
- **Counts stay exact.** Each test still requires one specific number of buttons. The number is
  computed, not relaxed, so an extra or missing control still fails.
- **A wrong probe fails loud.** If the probe disagreed with how the real settings form renders, the
  exact-count requirement in each test would go red. It cannot make a test pass quietly.
- **A test that cannot observe is disabled, not faked.** The checkbox-state test carries an
  `.enabled` condition and shows up as skipped. It does not pass vacuously.

**Module boundaries.** `Packages/FocusCore`, `Packages/FocusData` and `App/FocusBar` are untouched:
the patch changes three files under `App/FocusBarTests` and the comment header of
`scripts/check-test-run.sh`.

---

## 5. Code — curated key sources

> **Coverage — read this before assuming you're seeing everything.** This section embeds
> **94 of this part's 133 changed source lines (~70.7 %)**, counted by lines inside the fenced
> code blocks below, not estimated. The denominator is the patch's insertions + deletions:
> +109 / −24 across four files. The excerpts are taken from the files as they stand after the patch
> and include some unchanged context lines, so the ratio is an upper bound on the share of the
> changed lines shown. What is not shown is the reworded comments around the three counts
> and the lines the patch deleted. **The complete diff is archived** at
> [`../diffs/code.diff`](../diffs/code.diff), mapped in [`../15-patch.md`](../15-patch.md);
> `code.diff` is scoped to `App`, `Packages`, `project.yml` and `Makefile`, so the gate script's
> hunk is in [`../patches/part9.patch`](../patches/part9.patch) only.

### 5.1 The probe, in full: `HostedToggleBridging`

The new support type, with the comment that records what was observed in the hosted tree and why
the accessibility tree is no way around it.

```swift
/// Whether THIS host's SwiftUI renders a checkbox `Toggle` as a real `NSButton` — measured, not
/// assumed from an OS version number.
///
/// It did on every host this suite ran on through `v0.4.0`. On macOS 27.2.1 (Xcode 26.6) it does
/// not: a hosted `Toggle`, default or `.toggleStyle(.checkbox)`, leaves only a `KeyViewProxy` and a
/// `_FocusRingView` in the AppKit tree — no `NSControl`, and so no `state` to read. A `.borderless`
/// `Button` still bridges to `SwiftUIAppKitButton` there, and `.toggleStyle(.switch)` to an
/// `NSSwitch`. The accessibility tree is no way around it: `accessibilityChildren()` on the hosting
/// view is empty in the test host, as `findAllButtons`' own doc already says of AX properties.
///
/// So a count that includes the toggles is right on one kind of host and wrong on the other. Four
/// tests failed on exactly that (`presetActionRealHostedButtonClickAdoptsThePreset`,
/// `toggleRealHostedCheckboxesReflectTheirOwnValues`, `hostedRemovalButtonRemovesExactlyThatEntry`,
/// `wiredSettingsWindowReadsTheRealEnrichmentStore`). They take the expected count from
/// `checkboxButtons(for:)` instead of a literal, so each still asserts an EXACT count on either
/// host, and a test that needs a checkbox's `state` is enabled only where there is one to read.
///
/// The probe fails loud, not quiet: if it ever disagreed with how the real settings window
/// renders, the exact-count `#require` in those tests goes red rather than passing.
@MainActor
enum HostedToggleBridging {
    static let checkboxToggleIsAnNSButton: Bool = {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 240, height: 80),
            styleMask: [.titled], backing: .buffered, defer: false
        )
        // A programmatically created window releases itself on `close()` by default, on top of
        // ARC's own release at the end of this scope.
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let host = NSHostingView(rootView: Toggle("probe", isOn: .constant(true)))
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        return findAllButtons(in: host).count == 1
    }()

    /// How many `NSButton`s `findAllButtons` returns for `toggleCount` checkbox `Toggle`s on this
    /// host: all of them where a checkbox bridges, none where it does not.
    static func checkboxButtons(for toggleCount: Int) -> Int {
        checkboxToggleIsAnNSButton ? toggleCount : 0
    }
}
```

### 5.2 A count taken from the probe: the preset-button test

The three literals became three computed counts. This is one of them, with the comment that keeps
the reason for requiring an exact number before indexing.

```swift
        // `.borderless` bridges the three preset buttons to real `NSButton`s (the point of round
        // 14's style change), and `findAllButtons` walks the WHOLE tree depth-first, so on a host
        // where a checkbox `Toggle` is an `NSButton` it also picks up the two rendered later in
        // `body` — five, in render order. On a host where it is not (`HostedToggleBridging`), the
        // three preset buttons are all there is. Either way the count is exact, and the preset
        // buttons come first. `#require`, not `#expect`, before `buttons[index]` below (review
        // round 9, R9-F6 — R7-F8's class, missed by round 8's sweep): with fewer buttons the index
        // trapped, the host restarted, and the summary understated the run (mutation SV-preset).
        let expectedButtonCount = 3 + HostedToggleBridging.checkboxButtons(for: 2)
        try #require(
            buttons.count == expectedButtonCount,
            "sanity: the three preset buttons, and the two toggle checkboxes where this host bridges them, must all be found — expected \(expectedButtonCount)"
        )
```

### 5.3 A test enabled only where it can observe

The checkbox-state test and the debt it leaves on a host without checkboxes.

```swift
    /// Enabled only where there is a checkbox to read (`HostedToggleBridging`): on macOS 27.2.1 a
    /// hosted `Toggle` is no `NSButton` and exposes no `state`, so on such a host NOTHING proves
    /// the rendered checkbox reflects its own binding — the binding tests below still prove the
    /// `Binding` values, not that `body` hands each one to the right `Toggle`. Recorded as open
    /// debt in `docs/features/settings-presets/sad.md` §11, with its exit condition.
    @Test(
        "each toggle's real, hosted NSButton checkbox reflects the controller's OWN value at its position — not a placeholder shared with its sibling (AC-01/AC-07/US-08, review round 14 R14-3; round 15)",
        .enabled("this host renders a checkbox Toggle as an NSButton, so its state can be read") {
            await HostedToggleBridging.checkboxToggleIsAnNSButton
        },
        arguments: [
            (overtimeEnabled: true, autoStartEnabled: false),
            (overtimeEnabled: false, autoStartEnabled: true),
        ]
    )
```

### 5.4 A real test with a host-dependent half: the wired settings window

The count is polled for, then required; the mute checkbox's state is read only where the host has
a checkbox.

```swift
        let checkboxesBridge = HostedToggleBridging.checkboxToggleIsAnNSButton
        let expectedButtonCount = 3 + HostedToggleBridging.checkboxButtons(for: 3) + 1
        let loaded = await eventually {
            content.layoutSubtreeIfNeeded()
            let buttons = findAllButtons(in: content)
            guard buttons.count == expectedButtonCount else { return false }
            return !checkboxesBridge || buttons[5].state == .on
        }
        let buttons = findAllButtons(in: content)
        #expect(
            loaded,
            "the section's model must read the launch's real enrichment store, not a NoOp one — the seeded recent task renders its removal button and, where this host bridges checkboxes, the mute checkbox reads the seeded muted value (buttons: \(buttons.count), expected \(expectedButtonCount), states: \(buttons.map(\.state.rawValue)))"
        )
        try #require(
            buttons.count == expectedButtonCount,
            "presets ×3, one removal button for the seeded task, and — where this host bridges checkboxes — rhythm checkboxes ×2 and mute ×1"
        )
        if checkboxesBridge {
            #expect(buttons[5].state == .on, "the mute checkbox must read the seeded muted value back from the launch's real enrichment store")
        }
```

### 5.5 The gate script: what the CI runner has and has not shown

The only change outside `App/FocusBarTests`. It replaces a statement that the check had never run
on the CI runner with what the first run there showed.

```bash
# Every crashed run above came from the development machine's Xcode. On the CI runner this has only
# seen a clean run (2026-12-17, Xcode 26.6 build 17F113 — the same build as the development
# machine's that day), and it reported no restart. A crashed run has never been checked there: if a
# runner Xcode words the restart differently, this check passes silently.
```

There is no production module, user-facing surface or build configuration change in this part, so
those categories have nothing to show.

---

## 6. Testing / QA

- **Counts:** unchanged in number — FocusCore 89 tests / 16 suites, FocusData 63 / 12, app bundle
  515. No test was added or removed. Four were changed; one of them gained an enabling condition.
- **Gate command:** `make vet && make test`, packages *and* the app bundle, followed by
  `scripts/check-test-run.sh` (no test-host restart).
- **Before and after**, both run for this report on the development machine (Apple M4 Pro, macOS
  27.2.1, Xcode 26.6), 2026-12-18: the table in §1. The four failures at `90262f6` were:

  | Test | Found | Expected |
  |---|---|---|
  | `presetActionRealHostedButtonClickAdoptsThePreset` | 3 buttons | 5 |
  | `toggleRealHostedCheckboxesReflectTheirOwnValues` | 3 buttons | 5 |
  | `hostedRemovalButtonRemovesExactlyThatEntry` | 6 buttons | 9 |
  | `wiredSettingsWindowReadsTheRealEnrichmentStore` | 4 buttons | 7, with the mute checkbox on |

- **CI:** run 50102370550 on the `macos-26` runner, at `3da4fcc`, concluded `success` in both jobs
  (re-read for this report). Commit `8da9f4b` records that this run passed 515 of 515 app-bundle
  tests with none skipped, on macOS 26.7.3 with Xcode 26.6 build 17F113; the run's log was not
  re-read for this report.

**Measured NFRs:**

| Aspect | Target | Measured |
|---|---|---|
| Any product NFR | — | **Not applicable**: no production code changed, and no budget test was touched |
| Cost of the probe | none set | **Unmeasured.** One off-screen window and one hosted `Toggle`, built once per test process |

---

## 7. Independent review

**None in the SDD sense.** No clean-context review round was run on this change. It was written
and gated by its author, and merged by the owner through PR #9. That is a weaker assurance than the
features around it had, and it is stated here rather than implied away.

What stands in for a review is narrow:

- the before/after gate runs in §1, which show the four failures and their disappearance;
- the CI run on a host that *does* bridge checkboxes, which shows the same tests still pass with
  their full counts there.

Nobody independent checked the claim in §4 that a wrong probe can only fail loud.

---

## 8. Verification — it actually runs

**Run against the real app:** nothing, and nothing was owed. The patch changes no production code,
so there is no behaviour in the running app that it could alter.

**Covered by tests only:**
- The gate on the development machine at `c099196`: exit 0, 514 of 515 app-bundle tests passed, one
  skipped, no test-host restart.
- CI on the `macos-26` runner at `3da4fcc`: both jobs successful.

**Deferred (honest).**
- **The applied patch was gated on one host only.** `c099196` was built and tested on the
  development machine. CI ran the feature branch, not this squashed commit; the two have identical
  test sources, but the squash itself has never run on a host that bridges checkboxes.
- **The earlier parts' gates were not re-run for this report.** The stored series was checked for
  structure (every patch applies in order and reproduces its archived diff, §9), with the gates
  skipped: on this machine the gate of the preceding part is red for exactly the reason this part
  exists.
- **A crashed test run has never been seen on the CI runner.** `scripts/check-test-run.sh` detects
  a test host that crashed and restarted by a line in the result bundle. On the runner it has only
  seen a clean run. If a runner's Xcode words the restart differently, the check passes silently.

---

## 9. Release status

| Step | State |
|---|---|
| Implementation | ✅ `3da4fcc` + `8da9f4b` on `fix/gate-macos27-ci` |
| Review | ⚠️ none beyond the PR (§7) |
| Gate (`make vet && make test`) | ✅ exit 0 at `c099196`, run for this report |
| Changelog | — none: no user-visible change |
| PR | ✅ PR #9 → `main` |
| Merge to `main` | ✅ `b9ed59d`, 2026-12-17, merged by the owner |
| Tag | — none. `main` stays at `v0.4.0` |
| Patch series | ✅ structure verified through this part with the gates skipped (§8) |

- **Migration / rollback:** none. No schema, no stored data, no production code.
- **About this part's commit:** `c099196` is a squash of PR #9's source, based on `90262f6`. Two
  things PR #9 changed are **not** in it:
  - `.github/workflows/ci.yml` — the move of both CI jobs to the `macos-26` runner. The sequence
    has never carried `ci.yml`. A recipient who applies this part gets the test fix and not the CI
    change; on a `macos-15` runner the app target still does not build.
  - `docs/features/settings-presets/sad.md` — the §11 row that records the debt. Feature documents
    are not in the patch paths.

  It also does not carry `main`'s report-tooling `Makefile` targets, which have never been
  delivered as a part.

---

## 10. Evidence index

| Item | Value |
|------|-------|
| Milestone | none — gate repair after `v0.4.0` (**merged via PR #9 at `b9ed59d`, untagged**, §9) |
| Source commits | `3da4fcc` (the fix), `8da9f4b` (what the first `macos-26` run showed) |
| This part's commit | `c099196` (squash, base `90262f6`), 4 files, +109 / −24 |
| **Archived patch** | [`../patches/part9.patch`](../patches/part9.patch) · [`../diffs/code.diff`](../diffs/code.diff) (3 files, +105 / −22; the gate script is in the patch only) · [`../15-patch.md`](../15-patch.md) |
| Probe | `HostedToggleBridging` in `App/FocusBarTests/Support/ViewTreeSearch.swift` |
| Tests changed | 4, in `SettingsViewTests.swift` and `CompositionPersistenceTests.swift`; none added, none removed |
| Before | `90262f6`, development machine, 2026-12-18: 511 of 515 passed, 4 failed, exit 2 |
| After | `c099196`, same machine, same day: 514 of 515 passed, 1 skipped, exit 0 |
| CI | run 50102370550, 2026-12-17, `macos-26`, at `3da4fcc`: `success`, both jobs |
| Debt record | `docs/features/settings-presets/sad.md` §11, the row that names `HostedToggleBridging` |
| Gate | `make vet && make test` → exit 0; `check-test-run: no test-host restart` |

---

## 11. Known issues & what's next

**Owed from this part:**

- **Toggle render sites are proven in CI only.** On a host that does not bridge a checkbox `Toggle`
  to an `NSButton`, `toggleRealHostedCheckboxesReflectTheirOwnValues` is skipped and
  `wiredSettingsWindowReadsTheRealEnrichmentStore` does not assert its mute half. The binding tests
  still run everywhere, but they do not show that the form hands each binding to the right toggle.
  The proof stops existing anywhere on the day the runner image stops bridging checkboxes, and that
  would show only as a skipped test in a green run. Exit: the toggles are rendered through an
  `NSViewRepresentable` checkbox, or the probe is true on the development machine.
- **A count that only a bridging host can check can go stale unnoticed.** On the development
  machine the checkbox term of every count is zero, so a change that adds or removes a checkbox
  leaves the local gate green whatever the test expects. Only CI would see it.
- **Why CI was red from August is not known.** No run after 2026-08-09 was green. Only the
  2026-12-07 run's log was read; the logs of the August and September runs could no longer be
  retrieved.
- **The CI change is outside the patch sequence** (§9).
- **No independent review** of this change (§7).

**Carried forward from earlier parts (restated from the preceding part's §11; nothing in this
part's diff touches them, and they were not re-verified item by item):**

- **The on-screen click-through and VoiceOver pass.** Owed since Part 1, and overdue across every
  part so far.
- **Notification delivery latency is unmeasured.** The host-loop test with an injected `Clock` was
  never built.
- **`NotePromptModel.refresh()` is unbounded** (session-flow R2-F16): a full-history fetch plus one
  actor round-trip per session on every popover open.
- **Three untestable seams, accepted:** the notification delegate method bodies, the focus picker's
  rendered start buttons, the note prompt's Save click.
- **⌘Q during an in-flight `attachNote` can lose that note.**
- **A failed automatic `recordTaskName` pins the enrichment banner** until dismissed or relaunched.
- **session-flow's spec §7 KPIs** needed a 14-day dogfood window. It has not run; `v0.4.0` was
  tagged without it.
- **Real-app gaps in session-flow:** the sleep/wake and relaunch path of its AC-08 and the
  permission prompt of its AC-10 were not reproduced by hand.
- **No code-level timeout on the store open.**
- **The app-bundle wall-clock benchmarks are not isolated from cross-suite interleaving.**
- **settings-presets AC-12 residency test residuals:** three named gaps, unchanged.
- **Settings-window first paint and the accessibility pass are unmeasured.**
- **The `v0.2.0` dogfood KPI is unmet.** Tags `v0.2.0` and `v0.3.0` do not exist: only `v0.1.0` and
  `v0.4.0` are tagged (checked 2026-12-18).
- **`session-persistence` spec §8 open questions** (F18, F19, F20/F63, F161): still open.
- **Two FocusBar instances at once remains undefined.**
