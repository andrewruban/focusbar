---
status: Draft
owner: "Andrii R"
reviewers: ["Tech Lead"]
updated_at: "2026-12-17"
feature_size: "M"
---

# Test plan — today-worklog

A Today side in the popover that shows the day's focus figures and sessions as stored, and a copy
action that puts the same day on the clipboard as deterministic Markdown — truthful about what it
could not read, and at no cost to the timer.

The levels below were chosen by the plan's author under the owner's standing instruction to take
the recommended option; they were not confirmed one by one.

## Levels

`sad.md` declares `target_surfaces: [desktop-app]`, so the component and e2e-through-UI tiers apply;
visual-regression is web-only and is dropped.

| Level | Scope | Strategy (generic — no tool names) |
|---|---|---|
| Unit | Pure logic: `DayWindow`, `WorklogAggregator`, `WorklogFormatter` and its escaping — no I/O. | In-memory values with an injected clock and calendar. |
| Integration | A module against a real dependency it owns: `WorklogStore` against a real store; `SessionPersistenceCoordinator` and `TodayModel` wired together. | An ephemeral real SwiftData container — in-memory, or on disk in a temporary directory where durability, migration or latency is the point. A store double is used only to make a read or a write **fail** or to **count** calls, never to stand in for a passing store. |
| Component *(desktop-app)* | `TodayView`, `PopoverView` and the Worklog settings section hosted in isolation — state in, rendered output and interaction out. | Host the real view without booting the app; assert what is rendered and what a real control does. |
| E2E-through-UI *(desktop-app)* | A user story driven through the hosted popover against the real composition and an ephemeral store. | Real wiring from `AppComposition`, a pasteboard double that records what it was given. |
| Load | The numeric rows of spec §6. | The in-process benchmark convention already in this repo's test suites. |
| Contract | <!-- N/A: no boundary between two independently built participants; the worklog text format is pinned by the snapshot test under AC-09. --> | — |
| E2E | <!-- N/A: the only entry point is the UI; covered by e2e-through-UI. --> | — |

## AC coverage

| AC (spec.md §5) | Test name (intent-based) | Level | Expected outcome |
|---|---|---|---|
| AC-01 — four figures agree with the sessions | figures over a mixed day match the stored sessions | unit | Focus time, session count, pomodoro count and overtime total equal the fixture's values; an early-ended session counts as a session and not as a pomodoro; a session exactly at its planned length is a pomodoro |
| AC-01 | switching to Today shows the four figures | component + e2e-through-UI | The hosted Today side renders the four figures of the seeded day |
| AC-02 — one day per session, never split | a session recorded before the window is excluded and one recorded after midnight is counted whole | unit + integration | The window is half-open; a session at exactly the start is in, at exactly the end is out; a focus begun before midnight and recorded after it contributes its whole duration to the later day |
| AC-02 | day window follows the calendar across DST and a time-zone change | unit | Windows of 23 and 25 hours on the two transition days; after a zone change the window is the new zone's day |
| AC-03 — empty day | an empty day shows the no-sessions statement with zeros | unit + component | Every figure zero, the statement shown, the copy control disabled |
| AC-03 | copy on an empty day leaves the pasteboard untouched | integration | The pasteboard double receives no write |
| AC-03b — empty and incomplete | an empty day with an incomplete record shows the incomplete statement instead of the no-sessions statement | integration + component | Zeros with the incomplete statement; the no-sessions statement is absent; copy disabled |
| AC-04 — live update on a saved focus | a focus completing while Today shows appears without reopening | integration | After the save lands the model holds the new session; with an injected clock, within one second |
| AC-04 | a running focus contributes nothing | integration | Figures are unchanged while the focus runs |
| AC-04 | a completed focus that could not be saved is not shown as a session | integration | No line for it; the incomplete statement appears (with AC-13) |
| AC-05 — day change while visible | a visible Today view moves to the new day at the boundary | integration | With an injected clock and sleeper the model re-reads at the boundary and shows the new day within one minute; yesterday's sessions are gone |
| AC-05 | a day, clock or time-zone change notice triggers a re-read | integration | Each of the three notices causes one re-read with a fresh window |
| AC-05 | copy describes the day current at the moment of copying | integration | With the clock moved past midnight after loading, the copied text carries the new date or nothing is written — never yesterday's sessions under today's date |
| AC-06 — one line per session | lines are oldest first with time, focus portion, separate overtime, intent and note | unit | Order by recording time; overtime shown only when it rounds to at least one minute; focus portion always shown |
| AC-06 | the view's times and durations are the worklog's strings | unit + component | The view renders exactly the formatter's strings; region independence as in the AC-09 row below |
| AC-06 | a long list scrolls while figures and copy stay in view | component | With more sessions than fit, the summary and the copy control remain inside the visible area |
| AC-07 — missing intent and note | a session without intent or note is named Untitled and shows no note | unit | Blank-only intent and note read as absent; surrounding blank space trimmed; the line reads "Untitled" with no note separator |
| AC-07 | a session shown as zero minutes is still listed and counted | unit | The line is present, the session count includes it |
| AC-08 — a note or intent stored later | a note saved while Today shows appears on its line | integration | After the note save lands the line carries the note, without a side switch; within one second on an injected clock |
| AC-08 | an inherited intent stored later appears on its line | integration | Same, for the title write |
| AC-08 | a worklog copied earlier is not changed | integration | The text first given to the pasteboard double is unchanged after the later note |
| AC-09 — copy as Markdown | the worklog text matches the fixed grammar | unit | Byte-for-byte equality with the stored snapshot: heading with the date, three summary lines, a blank line, one line per session, one trailing line feed |
| AC-09 | the same day copied twice is identical, whatever the region settings | unit | 0 differing bytes between two copies; **as built** the region half is proven by construction, not by running under three regions: the formatter takes no locale, and a source check (`WorklogFormatterTests`, "the formatter source consults no locale, current calendar or current zone") fails if it starts to |
| AC-09 | copy confirms only when the pasteboard holds the text | integration + component | Confirmation shown and cleared after two seconds (injected sleeper) when the write is accepted |
| AC-09 | a refused pasteboard write says copying failed | integration + component | Failure statement shown, no confirmation |
| AC-09 | copying through the hosted popover puts the day on the pasteboard | e2e-through-UI | The real copy control, clicked, delivers the snapshot text for the seeded day |
| AC-10 — nothing leaves without the copy action | only the copy action writes to the pasteboard | integration | Loading, refreshing, switching sides and changing the setting leave the pasteboard double with zero writes |
| AC-10 | the session list is not selectable | component | The hosted list offers no selectable text |
| AC-10 | the feature has no other egress | unit | A source check finds the general pasteboard used in exactly one type, and no file write or network use in the feature's files |
| AC-11 — clean text whatever was typed | each escaped character is escaped | unit | One case per character in ADR-0006's set, each preceded by one backslash |
| AC-11 | line breaks and runs of blank space become one space | unit | Every session occupies exactly one line, for each line-break form |
| AC-11 | a plain web address is written as an angle-bracket link with its text unchanged, and a disguised one is escaped | unit | One case per web-address rule in ADR-0006 |
| AC-11 | typed text cannot become structure | unit | Inputs that would form a heading, list item, table row, code fence or link come out as literal text on one line |
| AC-12 — a failed read | a failed read is a distinct state and not an empty day | integration | The coordinator reports failure; the model is in the failed state with no figures |
| AC-12 | a failed read shows the could-not-load statement | component | The statement is shown, zeros are not, copy is disabled |
| AC-12 | copy after a failed read leaves the pasteboard untouched | integration | Zero writes |
| AC-12 | an unreadable overtime setting is a failed read, not the default *(added in review)* | integration | With the day readable and the preference read failing: the failed state, no figures, zero pasteboard writes; the day loads once the preference reads |
| AC-13 — incomplete: damaged session | a damaged session of today raises the statement and one of an earlier day does not | integration | Against a real store: damaged row inside the window raises it, outside does not; the readable sessions are still returned |
| AC-13 — incomplete: store not durable | a store that could not be opened raises the statement | integration | The statement is present for every read of this launch |
| AC-13 — incomplete: unsaved completion | a completed focus whose record failed to save raises the statement for its day only | integration | Present for the day of the failure, absent for a window that does not contain it |
| AC-13 | the statement survives dismissing the banner | integration + component | Dismissing the notice leaves the statement in the view |
| AC-13 | the copied worklog carries the statement as its own line | unit | The note line is present when incomplete and absent otherwise (two snapshots) |
| AC-14 — default counts overtime | a never-saved setting reads as on | integration | Against a real store with no preference row the read returns on |
| AC-14 | the summary always says which way the setting stands | unit | The overtime line carries the included or not-included wording on a day with overtime and on a day without |
| AC-15 — setting off | with the setting off focus time equals the sum of the focus portions | unit | Equality on the mixed fixture; overtime total identical in both settings |
| AC-15 | toggling off and on restores the earlier total and alters no session | unit + integration | Same total as before; stored sessions byte-identical before and after |
| AC-16 — setting persists and applies without restart | the saved setting survives a relaunch | integration | On-disk store, closed and reopened: the saved value is read back |
| AC-16 | a visible Today view follows a setting change | integration | After the save lands the model's figures follow the new value |
| AC-16 | the settings toggle reads and writes the preference | component | The hosted toggle shows the stored value, and changing it reaches the coordinator |
| AC-16 | a setting that cannot be saved is reported and the stored choice stays in effect | integration | The failure is counted and the existing notice raised; the model still reports the stored value |
| AC-17 — opens on Timer; banner and prompt on both sides | the popover resets to the Timer side on every open | component | After switching to Today and reopening, the Timer side shows |
| AC-17 | the banner and the note prompt stay visible and usable on the Today side | component + e2e-through-UI | Both rendered above the switch on either side; the prompt can be answered from the Today side; switching neither dismisses nor answers either |
| AC-18 — the timer is untouched | switching sides during a running session changes nothing in the session | integration | Controller state and menu-bar title text identical before, during and after the switches, for a focus and for a break |

**Migration** (no AC of its own; carried by AC-16 and `data-model.md`): `a store written at the
previous schema opens at the new one with every row intact` — integration, on disk. Sessions, notes,
settings and the sound preference are unchanged and the preference reads as on.

## Edge cases / error paths

- Read fails while a day is already shown (refresh after a store-revision change) → the view moves
  to the could-not-load state; the stale day is not kept on screen as if current.
- Read fails at the day boundary → could-not-load state for the new day, copy unavailable.
- Copy when the day changed since loading and the new day is empty → nothing written, empty state shown.
- Two store-revision changes in quick succession → the model ends on the latest stored state; an
  older read finishing late does not overwrite a newer one.
- The Today side is hidden while a read is in flight → its result is not applied after hiding, and
  no further reads happen while hidden.
- Session recorded at exactly local midnight → belongs to the new day.
- Session whose overtime rounds to zero minutes → no overtime on its line, still counted in the
  exact overtime total before rounding.
- Half-minute values (30 s, 90 s) → rounded up; totals equal the sum of the shown line values.
- Sleep-inflated overtime of many hours → reported as stored, formatted in hours and minutes, no cap.
- Intent or note at the 200-character limit, made only of escaped characters → one line, fully escaped.
- Intent that is only a line break → "Untitled".
- Note row present with no text (skipped) → no note shown, same as no row.
- Popover opened on the Timer side and closed without switching → zero worklog reads (spec §6).
- Preference write fails → counted, existing notice, toggle shows the stored value.
- A failed completed-focus save followed by relaunch → the day reads as complete (the named §11
  risk); a test pins this behaviour so a later change to it is deliberate.

## Test data

- Seed strategy: builder functions, as `data-model.md` lists — `makeStoredFocusSession`,
  `makeStoredWorklogPreference`, `makeWorklogDayStore(at:total:today:dayStart:)`. One shared "mixed
  day" fixture (early-ended, exact, overtime, untitled, noted, zero-minute) feeds the aggregator,
  the formatter snapshot and the hosted views, so the three cannot drift apart.
- Clock and calendar: injected fixed values — a Gregorian calendar in a named zone with DST for the
  boundary fixtures; no test reads the machine's clock, zone or region.
- Integration dependency: an ephemeral real SwiftData container, never a mocked store. Doubles only
  to force a failure or count calls.
- Pasteboard: a recording double behind `Pasteboarding`. No test writes to the machine's general
  pasteboard.
- Cleanup boundary: per test — each builds its own container; on-disk stores live in a unique
  temporary directory removed when the test ends.
- No PII: titles and notes are literal test strings.

## NFR validation (load)

Measured as spec §6 requires: inside the suite the gate runs, on the CI runner, on-disk store, one
unmeasured warm-up iteration, then p95 over at least 20 iterations. A developer-machine figure is
reported as such and does not close a row.

- Today view ready ≤ 100 ms p95 → 1 500 stored sessions, 50 today; from the show request to the
  model holding the aggregated day; assert p95 ≤ 100 ms.
- Copy to clipboard filled ≤ 100 ms p95 → same store; from the copy request to the pasteboard double
  holding the text; assert p95 ≤ 100 ms.
- Setting write ≤ 50 ms p95 → preference save through the coordinator; assert p95 ≤ 50 ms.
- 0 additional reads on the Timer side → a counting double around the popover-open path; assert 0
  worklog reads and no rise in history reads over the baseline before this feature.
- Live update ≤ 1 s and day change ≤ 60 s → injected clock and sleeper (the AC-04, AC-08 and AC-05
  rows); these are bounds on logic, not throughput.
- Determinism, day attribution, aggregation (0 differences) → the unit rows under AC-09, AC-02 and
  AC-01/AC-15.

The fetch alone was measured once during `data-model` at 0.98 ms p95 on a developer machine; that
figure informed the index decision and closes none of the rows above.

**Measured, developer machine (2026-12-17; Apple M4 Pro, macOS 27.2.1, debug build) — reported, not
closing:** `TodayWorklogBudgetTests`, on-disk store of 1 500 sessions with 50 today, one warm-up then
30 iterations (31 for the write).

| Row | p50 | p95 | max | Budget (p95) |
|---|---|---|---|---|
| Today view ready | 1.79 ms | 2.27 ms | 2.55 ms | 100 ms |
| Copy to clipboard filled | 1.90 ms | 2.11 ms | 4.56 ms | 100 ms |
| Setting write through the coordinator | 0.38 ms | 0.58 ms | 0.63 ms | 50 ms |

"Ready" ends when the model holds the aggregated day; SwiftUI drawing time is not in the figure. The
copy figure is against the pasteboard double; the real `NSPasteboard` write is not in it. The rows
close when the same suite runs on the CI runner.

**Measured, CI runner (2026-12-18; run 50263831840 at `ea3dfea`, `macos-26`, macOS 26.7.3, Xcode
26.6 build 17F113) — closing:** the same suite, figures from the run's log.

| Row | p50 | p95 | max | Budget (p95) |
|---|---|---|---|---|
| Today view ready | 2.77 ms | 3.35 ms | 3.51 ms | 100 ms |
| Copy to clipboard filled | 3.02 ms | 3.60 ms | 3.67 ms | 100 ms |
| Setting write through the coordinator | 0.69 ms | 0.89 ms | 0.95 ms | 50 ms |

The same limits apply: no drawing time, no real `NSPasteboard` write.

## CI placement

- On every PR, inside the gate: everything above — unit, integration, component, e2e-through-UI and
  the benchmarks. This repo has one gate and no scheduled suite.
- Not automated: spec §7's four KPIs (a 14-day dogfood log) and a look at the real app at ship time —
  pasting into a real Markdown renderer, and the popover on a real menu bar. `ship` reports which of
  these were run.
