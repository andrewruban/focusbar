---
status: Draft
owner: "Andrii R"
reviewers: ["Tech Lead", "Security Lead"]
updated_at: "2026-12-17"
feature_size: "M"
---

# Spec — today-worklog

> **Glossary:** [CONTEXT](./CONTEXT.md) — feature-scoped; project-wide engine terms are canonical in
> `docs/features/timer-core/contracts/public-api.md`, persistence terms in
> `docs/features/session-persistence/CONTEXT.md`, session-flow terms (focus intent, post-session
> note, live and reconciled completion) in `docs/features/session-flow/CONTEXT.md`, settings terms in
> `docs/features/settings-presets/CONTEXT.md`.
> **Reference module / docs / channels used:** `focusbar_v1_plan.md` §5 (F8, F9, R4, R8, R13, R14) ·
> `ROADMAP.md` Month 5 · `docs/architecture-map.md` · `docs/features/session-flow/spec.md` (US-05,
> §8 — the note this feature finally reads, and debt R2-F16) ·
> `Packages/FocusCore/Sources/FocusCore/Model/FocusSession.swift` (what a session record carries) ·
> `Packages/FocusData/Sources/FocusData/SessionStore.swift` (`recordCompletedFocus`, `loadHistory`
> — where the one stored timestamp comes from) ·
> `Packages/FocusData/Sources/FocusData/SessionEnrichmentStoring.swift` (what can and cannot be
> read about a note today) · `Packages/FocusCore/Sources/FocusCore/Engine/TimerEngine.swift`
> (`reconcile` — how overtime accrues across sleep) · `App/FocusBar/Popover/PopoverView.swift` (the
> current single-column popover).

## 1. Context

**What we're solving.** FocusBar records every completed focus — planned, actual and overtime
durations, the focus intent, the post-session note — and then shows none of it back. The Engineer
who ran six sessions today cannot see how much focused time that was, and the engineer who has to
write a stand-up update or fill a time-sheet at the end of the day reconstructs it from memory,
which is exactly the work the notes and intents were captured to avoid. The data exists; there is no
way to read it.

**Why now.** This is Month 5 of `ROADMAP.md` (`v0.5.0`), and its inputs have been in place since
`v0.4.0` shipped: `session-flow`'s US-05 justified the post-session note with "so that the worklog
Month 5 builds has real content instead of a bare duration". Until this feature exists, focus intent
and notes are written and never read by anything the Engineer can see.

**The committed approach.** Add a Today side to the popover — behind a two-segment Timer | Today
switch — that reports today's focus-time total, session count, pomodoro count and overtime total,
lists today's sessions, and copies the same content to the clipboard as a Markdown worklog on one
explicit action. The feature reads what is already recorded and reports it honestly rather than
filling gaps with derived values: a worklog line carries the time the session was recorded and its
duration, not an invented start-to-end range; break counts are left out because breaks are not
recorded anywhere. Three inputs shaped that choice. The competitive scan (thin: two products
verified, three seen only in search snippets) found no verified tool that pairs a one-click,
paste-ready day log carrying task and note with a summary that keeps planned and overtime time
apart — the tools found either export files or are generic time trackers. The failure-mode pass's
sharpest finding was that a single implausible stored value reaches the headline number unchecked —
an ordinary lid-close during a focus is recorded as hours of overtime (`TimerEngine.reconcile`
accrues it without a cap) and, with overtime counted as focus time, lands in today's total — so the
spec keeps overtime visible as its own figure on every line and in the summary, and carries the
question of guarding the headline as an open question rather than silently trusting it. And R14's own bar — a format that is "stable and
human-readable" — is read here as a worklog the Engineer can paste without editing, which is why
the format is fixed, independent of the Mac's region settings, and immune to whatever characters a
task name or note contains.

**Traceability.** `focusbar_v1_plan.md` R13 ("Today view aggregates: total focus time, completed
sessions, pomodoro count, breaks taken, skipped breaks, total overtime"), R14 ("Copy today as
Markdown produces a worklog (time ranges, task, note) to the clipboard. Format is stable and
human-readable"), R4 ("count overtime as focus time (default: yes) — affects stats aggregation only,
not stored raw values"), R8 (today summary in the popover).

Decisions the owner made in the interview (2026-12-17), each a deliberate deviation or
interpretation:

- **Break counts are out of `v0.5.0`** — R13's "breaks taken, skipped breaks" is not delivered. The
  engine emits a record per completed focus only, so nothing about a break is stored, and the
  release stays a reader of recorded sessions (§3).
- **A worklog line shows the recorded time and the duration, not a time range** — R14's "time
  ranges" is not delivered literally. No start time is stored, and "end minus actual duration" is
  wrong whenever the focus was paused (§3).
- **Today is the local calendar day and a session belongs to the day it was recorded in.** The
  stored timestamp is the moment of recording, so a focus that ended while the Mac slept is
  attributed to the wake time. The owner accepted this as a known inaccuracy (§3).
- **Today lives behind a Timer | Today switch in the popover**, matching the roadmap's "Today
  popover tab". R8 lists "today's summary" among the things the popover shows when it opens; with
  the switch the summary is one click away instead. The owner chose the switch with that cost
  stated in the option.
- **The overtime-as-focus setting (R4) is in scope**, on by default.

Decisions taken by the author of this draft without asking, under the owner's standing instruction
of 2026-12-17 to take the recommended option. They are recorded here so that none of them reads as
an owner decision; any of them can be reopened in `clarify`:

- A pomodoro is a completed focus that ran at least its planned duration; a session is every
  completed focus of the day (AC-01).
- The session list and the worklog are ordered oldest first (AC-06).
- A session with no focus intent is shown as "Untitled"; a missing note is simply absent (AC-07).
- The worklog's dates, times and durations do not follow the Mac's language or region (AC-09).
- The copy action is unavailable on an empty day and when today's sessions cannot be read (AC-03,
  AC-12).
- The popover opens on the Timer side every time (AC-17). Together with the owner's choice of the
  switch this is what keeps R8's summary off the popover's opening face on every open, not only the
  first; remembering the last side shown would soften that and is the alternative to weigh.
- Each line shows the focus portion and the overtime as two separate values, so the lines add up to
  the total whichever way the setting is switched (AC-06, AC-15).

## 2. Goals

- The Engineer can see, at any point in the day, how much focused time they have actually put in
  and how it breaks down into sessions, pomodoros and overtime.
- The Engineer can hand the day over — to a stand-up, a time-sheet, a journal — as text that needs
  no editing after pasting.
- Every number and every line the feature shows can be traced to a recorded session, and where the
  record is known to be incomplete the feature says so instead of presenting a partial day as a
  whole one.

## 3. Non-goals

- **No break statistics.** Breaks taken and skipped are not shown, because nothing about a break is
  recorded; starting to record them is a write-side change with its own schema stage and belongs to
  a later release. Statistics for breaks will begin on the day that ships, not retroactively.
- **No start time and no start-to-end ranges.** Only the moment a session was recorded exists. A
  derived start would be wrong for every paused focus, and recording a real one is a write-side
  change that would also leave every earlier session without it.
- **No correction of recorded values.** The feature does not edit, delete, cap or re-attribute a
  stored session: a reconciled completion keeps its recording time, and a session whose overtime was
  inflated by sleep keeps its overtime. Whether the headline should be guarded against such a value
  is §8's first open question; changing what gets recorded is outside this feature.
- **No days other than today.** No history browser, no yesterday, no weekly or monthly totals, no
  streaks, no goals. `v0.5.0` is one day's view; a history view is a separate feature.
- **No export other than the clipboard.** No file is written, nothing is shared or transmitted (N4),
  and there is no format other than Markdown.
- **No change to when or how the post-session note is asked for.** The worklog shows the notes that
  exist; making the prompt reach more sessions is `session-flow` territory.
- **No custom day boundary.** A day starts at local midnight; a configurable start hour for night
  work is not offered.
- **No engine API changes.** `TimerEngine`'s frozen public contract and `FocusSession` are
  untouched; everything this feature needs is read from, or stored beside, what already exists.

## 4. User stories

### US-01: See today's totals

**As an** Engineer
**I want** to see today's focus-time total, session count, pomodoro count and overtime total
**So that** I know how much focused work the day really held without adding it up myself

### US-02: See today's sessions

**As an** Engineer
**I want** each of today's sessions listed with when it was recorded, how long it ran, what it was
for and what came of it
**So that** I can see where the total comes from and recall the day in order

### US-03: Copy today as Markdown

**As an** Engineer
**I want** to copy today's worklog to the clipboard with one action
**So that** I can paste it into a stand-up, a time-sheet or my notes without retyping or editing

### US-04: Choose whether overtime counts as focus time

**As an** Engineer
**I want** a setting that decides whether overtime is included in the focus-time total
**So that** the headline number matches how I account for my time

### US-05: Know when today's numbers are incomplete

**As an** Engineer
**I want** to be told when today's record is incomplete or cannot be read
**So that** I never paste a partial day somewhere as if it were the whole one

### US-06: Keep the timer within reach

**As an** Engineer
**I want** the Today side to sit beside the timer without hiding or disturbing it
**So that** looking at my day never costs me a notice, a note prompt or a running session

### US-07: Paste clean text whatever I typed

**As an** Engineer
**I want** the worklog to stay well-formed whatever characters my task names and notes contain
**So that** a stray symbol in a note never breaks the document I paste it into

## 5. Acceptance criteria

### AC-01 (US-01) — happy path

**Given** an Engineer with several sessions attributed to today, among them one ended before its
planned duration and one that ran into overtime
**When** they switch the popover to the Today view
**Then** they see four figures that agree with those sessions: the focus-time total, the number of
sessions (every completed focus of today, including the one ended early), the number of pomodoros
(only the sessions that ran at least their planned duration) and the overtime total

### AC-02 (US-01) — domain invariant

**Given** an Engineer with one session recorded before local midnight and one focus that started
before midnight and was recorded after it
**When** they look at the Today view after midnight
**Then** the first session is not counted at all and the second is counted in full — day attribution
puts every session in exactly one day, the day it was recorded in, and never splits a session
between two days

### AC-03 (US-01) — happy path, empty day

**Given** an Engineer with no session attributed to today
**When** they switch to the Today view
**Then** they see that there are no sessions yet today, with every figure at zero, and the copy
action is unavailable so that nothing replaces what is already on the clipboard

### AC-04 (US-01) — cross-context

**Given** an Engineer looking at the Today view while a focus is running
**When** that focus completes and is recorded
**Then** the figures and the session list include it without the popover being closed and reopened —
and until that moment the running session contributes nothing to any figure

### AC-05 (US-01) — domain invariant

**Given** an Engineer whose popover has stayed open across local midnight
**When** they next see the Today view or use the copy action
**Then** both describe the day that is current at that moment — yesterday's sessions are never shown
or copied under today's date

### AC-06 (US-02) — happy path

**Given** an Engineer with several sessions attributed to today
**When** they look at the Today view
**Then** they see one line per session, oldest first, each showing the time the session was
recorded, its focus portion (its duration without overtime), its overtime as a separate value when
there is any, its focus intent and its post-session note — so that an unusually large contribution
to a total can always be traced to its own line

### AC-07 (US-02) — domain invariant

**Given** an Engineer with a session that has no focus intent and no post-session note
**When** they look at its line in the Today view or in the copied worklog
**Then** the line names the session "Untitled" instead of leaving the task blank, and shows nothing
at all where a note would be — a session is never dropped from the list or from a count for lacking
either

### AC-08 (US-02) — cross-context

**Given** an Engineer whose session was recorded earlier today and whose post-session note, or whose
inherited focus intent, was stored only afterwards
**When** they next see the Today view or use the copy action
**Then** the line shows the note and the intent as they stand at that moment — a worklog copied
earlier is a snapshot and is not changed by it

### AC-09 (US-03) — happy path

**Given** an Engineer with at least one session attributed to today
**When** they use the copy action in the Today view
**Then** the clipboard holds the worklog as Markdown text — a heading carrying today's date, the
same summary figures the Today view shows, and one worklog line per session in the same order — the
Today view confirms that the copy happened, and copying again with nothing changed yields exactly
the same text, whatever language or region the Mac is set to

### AC-10 (US-03) — authorization

**Given** an Engineer using the app in any state
**When** they have not used the copy action
**Then** nothing about their sessions leaves the app: session text reaches the clipboard only as the
direct result of the Engineer's own copy action, and the feature never writes it to a file and never
transmits it

### AC-11 (US-07) — domain invariant

**Given** an Engineer whose focus intent or post-session note contains a line break or characters
that carry meaning in Markdown
**When** they copy the worklog and paste it where Markdown is rendered
**Then** that session still occupies exactly one line and its text reads literally — text the
Engineer typed never becomes a heading, a list item, a table, a code block or a link, and never
changes how the lines around it are rendered

### AC-12 (US-05) — error

**Given** an Engineer whose stored sessions cannot be read at the moment
**When** they switch to the Today view
**Then** the view says, in plain language, that today's sessions could not be loaded — it does not
show zeros as though the day were empty — and the copy action is unavailable, leaving the clipboard
as it was

### AC-13 (US-05) — cross-context

**Given** an Engineer whose history is known to be incomplete — some stored sessions were unreadable
and were skipped, or sessions are not being kept durably during this launch
**When** they look at the Today view or copy the worklog
**Then** the view states that today's figures may be incomplete and the copied worklog carries the
same statement as a line of its own — and this stays true after the corresponding notice banner has
been dismissed

### AC-14 (US-04) — happy path

**Given** an Engineer who has never changed the overtime-as-focus setting, and a session today that
ran into overtime
**When** they look at the Today view or copy the worklog
**Then** the focus-time total includes that overtime, the overtime total is still shown as its own
figure, and the summary says that overtime is included in the focus time

### AC-15 (US-04) — domain invariant

**Given** an Engineer with sessions today that ran into overtime
**When** they turn the overtime-as-focus setting off
**Then** the focus-time total equals the sum of the focus portions shown on the lines, the overtime
total is unchanged, the summary says that overtime is not included, no stored session is altered —
and turning the setting back on restores exactly the total shown before

### AC-16 (US-04) — cross-context

**Given** an Engineer who changes the overtime-as-focus setting in the settings window
**When** they next see the Today view, or quit and relaunch the app
**Then** the Today view and the worklog follow the new choice without a restart, and the choice is
still in effect after the relaunch

### AC-17 (US-06) — cross-context

**Given** an Engineer with a notice banner or a post-session note prompt pending
**When** they open the popover and switch between the Timer side and the Today side
**Then** the popover opens on the Timer side, and the banner and the prompt stay visible and usable
on both sides — switching to Today never hides, dismisses or answers either of them

### AC-18 (US-06) — domain invariant

**Given** an Engineer with a focus or a break in progress
**When** they switch to the Today side, look around and switch back
**Then** the session has gone on untouched — not paused, not restarted, not ended — and the
menu-bar title has kept showing it throughout

### Worklog shape (illustrative, not an acceptance criterion)

The exact grammar is fixed in `design` and pinned by a snapshot test; this shows the intent.

```markdown
## Worklog — 2026-12-17

- Focus time: 1h 12m
- Sessions: 3 · Pomodoros: 2
- Overtime: 10m (included in focus time)

- 10:25 · 25m — Review PR 482 — merged after two fixes
- 11:10 · 25m +10m overtime — Draft the migration plan
- 14:02 · 12m — Untitled
```

## 6. Non-functional requirements

| Aspect | Target | Measurement |
|---|---|---|
| Today view ready after switching to it | ≤ 100 ms p95 with 1 500 stored sessions, 50 of them today | in-process benchmark from the switch to figures and list available |
| Copy action to clipboard filled | ≤ 100 ms p95 on the same data | in-process benchmark |
| Cost added to opening the popover on the Timer side | ≤ 10 ms p95 on the same data | in-process benchmark of the popover-open path, before and after |
| Overtime-as-focus setting write | ≤ 50 ms p95 | in-process benchmark, the existing settings-write budget convention |
| Worklog determinism | 0 differing bytes between two copies of the same sessions under the same setting, across 3 region settings | snapshot test of the formatter on a fixed fixture |
| Day attribution | 0 misattributed sessions over a fixture covering local midnight, both DST transitions and a time-zone change | unit tests with an injected clock and calendar |
| Aggregation | 0 discrepancies between each figure, taken before display rounding, and the stored durations over a fixture mixing early-ended, exact and overtime sessions, in both settings; display rounding is governed separately by §8's second question | unit tests |

## 6.1 Security / privacy

- **Data classification:** Confidential — unchanged from `session-flow`: focus intents and
  post-session notes are free text that may name projects or clients. This feature stores one new
  value, a yes-or-no preference, which is not sensitive.
- **Personal data touched:** No new personal data is collected. Existing focus intents and notes are
  read and, on the Engineer's copy action, placed on the system clipboard — the first place this
  text can leave the app's sandboxed store.
- **AuthZ/AuthN impact:** None new. Single user, same App Sandbox container. The one new boundary is
  the clipboard, crossed only on an explicit action (AC-10).
- **Abuse cases:**
  - Confidential task names and notes reaching the clipboard, where clipboard-history tools and a
    shared clipboard between the Engineer's devices can pick them up: the app copies only on the
    Engineer's explicit action and never on its own (AC-10); how the copied text is marked for such
    tools is §8.
  - Text typed into a task name or note planting a clickable link or restructuring a shared report
    once pasted: user text is always rendered literally and confined to one line (AC-11).
  - A partial day presented as complete and pasted into a time-sheet: the view and the worklog both
    carry an explicit statement when the record is incomplete (AC-13), and a read failure is never
    shown as an empty day (AC-12).
  - The day's task list exposed on a shared screen the moment the popover opens: the popover always
    opens on the Timer side; the session list appears only after the Engineer switches (AC-17).
  - The copy action silently destroying clipboard content the Engineer still needs: it is
    unavailable when there is nothing to copy (AC-03, AC-12).
- **Security review:** N/A — no new authorization boundary, no network, no new stored personal data;
  the one new egress (the clipboard) is user-initiated and covered by AC-10 and AC-11.

## 7. Metrics / KPIs

All four are measured from a dogfood log over 14 consecutive days of daily use after the feature is
merged. That window is itself a carried debt — the equivalent window for `v0.4.0` was never run — so
the measurement plan is: keep a dated log file from the first day of use and report the four counts,
or report "not run" in the part report rather than a target met.

- **Worklog use** — baseline: 0 (the feature does not exist); target: the worklog is copied on at
  least 8 of the 10 working days in the window.
- **Hand-edits after pasting** — baseline: 0 entries (no worklog exists to edit); target: at most 1 log entry of "I had to fix
  the pasted worklog by hand", counting both broken structure and wrong numbers.
- **Disputed totals** — baseline: 0 entries (no Today total exists to dispute); target: 0 log entries of "today's total did not match
  what I did" other than the two inaccuracies this spec names in advance (a reconciled completion's
  recording time, and overtime inflated by sleep), which are counted separately to size §8's first
  question.
- **Perceptible lag** — baseline: 0 entries (no Today view exists); target: 0 log entries of the
  popover or the Today side feeling slow to appear.

## 8. Open questions

- [ ] Should the focus-time total be guarded against overtime inflated by sleep? A focus left
  running when the lid closes is recorded with the whole sleep as overtime (`TimerEngine.reconcile`
  has no cap), and with the overtime-as-focus setting on by default it lands in today's headline.
  Default now: report stored values unchanged; the session's own line shows its overtime, so the
  source of an outsized total is visible (AC-06), and turning the setting off removes it from the
  headline. — owner: Andrii R, due: before `sdd:design`.
- [ ] How are durations rounded for display, given that every line and every total is shown in whole
  minutes? Default now: each line value is rounded to a whole minute and each total is the sum of
  the values shown, so the worklog always adds up, at the cost of a total differing from the exact
  stored sum by under a minute per session. AC-15's "equals the sum of the focus portions shown on
  the lines" is written against this default and must be reworded if the answer changes; §6's
  aggregation row is deliberately stated before rounding so that it holds either way. — owner:
  Andrii R, due: before `sdd:design`.
- [ ] What is the read path for "today's sessions with their recorded time, intent and note"?
  `SessionStoring.loadHistory()` returns every session without a timestamp, and
  `SessionEnrichmentStoring` can say whether a note was resolved but cannot return its text. Default
  now: a new read-only capability beside the existing ones in the persistence adapter, reached
  through `SessionPersistenceCoordinator` like every other store access, leaving the frozen engine
  ports untouched. — owner: Tech Lead, due: before `sdd:design`.
- [ ] Does that read path also close `session-flow`'s carried debt R2-F16 (`NotePromptModel.refresh`
  reads the whole history and asks about each session separately on every popover open)? Default
  now: in scope only if the new read capability closes it without a second design; otherwise it
  stays a carried debt and the popover-open budget in §6 is met some other way. — owner: Tech Lead,
  due: before `sdd:tasks`.
- [ ] Where is the overtime-as-focus setting stored, and does it need a new schema stage? Default
  now: stored beside the sound-mute preference by the same pattern, as an additive schema stage. —
  owner: Tech Lead, due: before `sdd:data-model`.
- [ ] Should the copied text be marked so that clipboard-history tools and the shared clipboard
  between devices skip it? Default now: no special marking — plain text that pastes everywhere,
  with the exposure named in the user guide. — owner: Andrii R, due: before `sdd:design`.
