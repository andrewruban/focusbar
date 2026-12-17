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
spec keeps overtime visible as its own figure on every line and in the summary, and records in §8
the decision not to guard the headline — a decision, with its reason, rather than silent trust. And R14's own bar — a format that is "stable and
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
an owner decision; any of them can be reopened. The architecture decisions taken the same way are
in `sad.md` and its six ADRs:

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
- Every tightening made in `clarify` (2026-12-17) — 17 findings and three of §8's questions — was
  resolved the same way, by the author taking the recommended reading. The ones that change what
  the Engineer sees: a store that cannot be opened shows this launch's sessions with a statement
  that the figures may be incomplete, while a failed read shows an error (AC-12, AC-13); a visible
  Today view updates by itself when a session or a note is saved and when the day changes (AC-04,
  AC-05, AC-08); text the Engineer typed is escaped rather than stripped (AC-11); the session list
  is written in the worklog's fixed format and cannot be selected piecemeal (AC-06, AC-10).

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
  inflated by sleep keeps its overtime. §8's first entry records why the headline is not guarded
  against such a value; changing what gets recorded is outside this feature.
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

### AC-03b (US-05) — cross-context, empty and incomplete

**Given** an Engineer with no readable session attributed to today, while today's record is known
to be incomplete in the sense of AC-13
**When** they switch to the Today view
**Then** the view shows the figures at zero together with the statement that today's figures may be
incomplete, and does not claim that there are no sessions today — the copy action is unavailable,
as on any day with nothing to copy

### AC-04 (US-01) — cross-context

**Given** an Engineer looking at the Today view while a focus is running
**When** that focus completes and its record is saved to the store
**Then** the figures and the session list include it within one second, without the popover being
closed and reopened — until that moment the running session contributes nothing to any figure, and
a completed focus whose record could not be saved is not shown as a session: the Today view reports
only what the store holds, and AC-13 covers what the Engineer is told meanwhile

### AC-05 (US-01) — domain invariant

**Given** an Engineer whose popover has stayed open across local midnight
**When** the day changes
**Then** a Today view that is visible at that moment switches to the new day by itself within one
minute, and the copy action always describes the day that is current at the moment it is used —
yesterday's sessions are never shown or copied under today's date

### AC-06 (US-02) — happy path

**Given** an Engineer with several sessions attributed to today
**When** they look at the Today view
**Then** they see one line per session, oldest first, each showing the time the session was
recorded, its focus portion (its duration without overtime), its overtime as a separate value when
there is any, its focus intent and its post-session note — so that an unusually large contribution
to a total can always be traced to its own line. The times and durations are written exactly as the
copied worklog writes them, whatever language or region the Mac is set to. When the sessions do not
all fit, the list scrolls while the figures and the copy action stay in view; the view may shorten
a long line to fit, and the copied worklog always carries the full text

### AC-07 (US-02) — domain invariant

**Given** an Engineer with a session that has no focus intent and no post-session note — an intent
or a note made only of blank space counts as missing, and blank space around either is not shown
**When** they look at its line in the Today view or in the copied worklog
**Then** the line names the session "Untitled" instead of leaving the task blank, and shows nothing
at all where a note would be — a session is never dropped from the list or from a count for lacking
either, nor for being so short that its duration is shown as zero minutes

### AC-08 (US-02) — cross-context

**Given** an Engineer whose session was recorded earlier today and whose post-session note, or whose
inherited focus intent, was stored only afterwards
**When** the note or the intent is saved
**Then** a Today view that is visible at that moment shows it on the session's line within one
second, without switching sides or reopening the popover, and any later view or copy shows the note
and the intent as they then stand — a worklog copied earlier is a snapshot and is not changed by it

### AC-09 (US-03) — happy path

**Given** an Engineer with at least one session attributed to today
**When** they use the copy action in the Today view
**Then** the clipboard holds the worklog as Markdown text — a heading carrying today's date, the
same summary figures the Today view shows, and one worklog line per session in the same order — the
Today view shows a confirmation for two seconds once the clipboard really holds the text, and says
instead that copying failed if it does not; copying again with nothing changed yields exactly the
same text, whatever language or region the Mac is set to

### AC-10 (US-03) — authorization

**Given** an Engineer using the app in any state
**When** they have not used the copy action
**Then** nothing about their sessions leaves the app: the copy action — its button, and a keyboard
equivalent for that same button if one is offered — is the only way session text reaches the
clipboard; the text of the session list cannot be selected and copied piecemeal, and the feature
never writes session text to a file and never transmits it

### AC-11 (US-07) — domain invariant

**Given** an Engineer whose focus intent or post-session note contains a line break or characters
that carry meaning in Markdown
**When** they copy the worklog and paste it where Markdown is rendered
**Then** that session still occupies exactly one line and, once rendered, its text reads exactly as
typed: every line break has become a single space, and characters that would otherwise be read as
Markdown are escaped, so that text the Engineer typed never becomes a heading, a list item, a table,
a code block or a link with hidden target, and never changes how the lines around it are rendered.
A plain web address the Engineer typed reads as typed once rendered and is not altered inside; in
the raw text it is enclosed in angle brackets (ADR-0006, "As built"). The escaping is visible as extra backslashes
where the worklog is pasted as plain text; that cost is accepted, because Markdown is the format
this feature promises

### AC-12 (US-05) — error

**Given** an Engineer whose store is in use but whose attempt to read today's sessions from it
fails
**When** they switch to the Today view
**Then** the view says, in plain language, that today's sessions could not be loaded — it does not
show zeros as though the day were empty — and the copy action is unavailable, leaving the clipboard
as it was

### AC-13 (US-05) — cross-context

**Given** an Engineer whose record of today is known to be incomplete, which means any of three
things: a stored session recorded today is damaged and was skipped; the store could not be opened at
launch, so only the sessions of this launch are held and they are not kept durably; or a focus
completed during this launch and its record could not be saved
**When** they look at the Today view or copy the worklog
**Then** the view shows the sessions it does hold, states that today's figures may be incomplete,
and the copied worklog carries the same statement as a line of its own — this stays true after the
corresponding notice banner has been dismissed and lasts as long as the condition does: a damaged
session of an earlier day does not raise it, a failed save stops raising it once the record is
saved, and the day's end clears it

### AC-14 (US-04) — happy path

**Given** an Engineer who has never changed the overtime-as-focus setting, and a session today that
ran into overtime
**When** they look at the Today view or copy the worklog
**Then** the focus-time total includes that overtime, the overtime total is still shown as its own
figure, and the summary says that overtime is included in the focus time — the summary always says
which way the setting stands, on a day without any overtime as well, so that the worklog's shape
does not depend on the day's content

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
| Work added to opening the popover on the Timer side | 0 additional reads of stored sessions | test with a counting store double around the popover-open path |
| Overtime-as-focus setting write | ≤ 50 ms p95 | in-process benchmark, the existing settings-write budget convention |
| Live update of a visible Today view (AC-04, AC-08) | ≤ 1 s from the save to the view showing it | test with an injected clock |
| Day change of a visible Today view (AC-05) | ≤ 60 s after local midnight | test with an injected clock |
| Worklog determinism | 0 differing bytes between two copies of the same sessions under the same setting, across 3 region settings | snapshot test of the formatter on a fixed fixture |
| Day attribution | 0 misattributed sessions over a fixture covering local midnight, both DST transitions and a time-zone change | unit tests with an injected clock and calendar |
| Aggregation | 0 discrepancies between each figure, taken before display rounding, and the stored durations over a fixture mixing early-ended, exact and overtime sessions, in both settings; display rounding is governed separately by §8's second question | unit tests |

> **How the latency rows are measured.** Each benchmark runs inside the test suite that the gate
> (`make test`) runs, on the CI runner, against an on-disk store: one unmeasured warm-up iteration,
> then p95 over at least 20 iterations. A figure taken on a developer machine is reported as such
> and does not close the row.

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

- [x] ~~Should the focus-time total be guarded against overtime inflated by sleep?~~ — **resolved
  in `clarify` (2026-12-17): no guard.** A focus left running when the lid closes is recorded with
  the whole sleep as overtime (`TimerEngine.reconcile` has no cap), and with the overtime-as-focus
  setting on by default it lands in today's headline. The feature reports stored values unchanged
  (§3, "No correction of recorded values"): the session's own line shows its overtime, so the source
  of an outsized total is visible (AC-06), and turning the setting off removes it from the headline
  (AC-15). The cause is on the recording side and stays a named debt for the part report, sized by
  §7's "Disputed totals". Resolved by the draft's author under the owner's standing instruction to
  take the recommended option — not an owner decision; reopen it if the headline matters more than
  the read-only scope.
- [x] ~~How are durations rounded for display?~~ — **resolved in `clarify` (2026-12-17).** Every
  duration is shown in whole minutes, rounded to the nearest minute with a half minute rounding up.
  A line shows its overtime only when the rounded overtime is at least one minute; its focus portion
  is always shown, as zero minutes if need be. Each total is the sum of the values shown on the
  lines, so the worklog always adds up (AC-15), at the cost of a total differing from the exact
  stored sum by at most half a minute per value. The session and pomodoro counts are decided by the
  exact stored durations, never by rounded ones. §6's aggregation row is stated before rounding and
  holds either way. Resolved by the draft's author under the same standing instruction.
- [x] ~~What is the read path for "today's sessions with their recorded time, intent and note"?~~
  — **resolved in `design` (2026-12-17):** a read-only `WorklogReading` port in the persistence
  adapter (`adr/0001`), read by `SessionPersistenceCoordinator`, which also judges whether the day
  is complete (`adr/0002`). The frozen engine ports are untouched.
- [x] ~~Does that read path also close `session-flow`'s carried debt R2-F16?~~ — **resolved in
  `design` (2026-12-17): no.** The new port answers a different question than
  `NotePromptModel.refresh` asks, so closing the debt would need a second design. It stays a carried
  debt (`sad.md` §11); this feature adds no read to that path, which §6's zero-reads row pins.
- [x] ~~Where is the overtime-as-focus setting stored, and does it need a new schema stage?~~ —
  **resolved in `design` (2026-12-17):** a fixed-id row added by an additive `SchemaV4` stage,
  behind its own two-method port rather than beside the sound-mute preference's port (`adr/0004`).
  The exact model and the migration files are `data-model`'s output.
- [x] ~~Does the day fetch need an index on the recording time to meet §6's 100 ms row at 1 500
  stored sessions?~~ — **resolved in `data-model` (2026-12-17): no index.** The fetch of the day's
  sessions and their notes measured 0.98 ms at the 95th percentile on an on-disk store of 1 500
  sessions with 50 in the day, and the platform's index declaration needs a newer system than the
  app's minimum (`data-model.md`, Indexes). Resolved by the draft's author on that measurement,
  under the owner's standing instruction — not an owner decision.
- [x] ~~Does "a plain web address stays as typed" (AC-11) mean the raw text or the rendered text?~~
  — **resolved in `review` (2026-12-17): the rendered text.** A bare address containing `__` or `~~`
  becomes emphasis or strike-through where bare addresses are not linked, which breaks AC-11's own
  "reads exactly as typed"; the address is therefore written between angle brackets, where nothing
  inside is parsed and nothing inside is changed (`adr/0006`, "As built"). The cost is two visible
  brackets where the worklog is pasted as plain text. Resolved by the author under the owner's
  standing instruction — not an owner decision; AC-11's sentence was reworded to say so.
- [x] ~~What does the Today view show when the overtime setting cannot be read?~~ — **resolved in
  `review` (2026-12-17): the could-not-load state of AC-12, not the default.** AC-14's default is
  for a setting that was never changed; a setting that could not be read is unknown, and a total
  computed under a guess would be shown and copied as fact (`adr/0002`, "As built"). Resolved by
  the author under the same standing instruction — not an owner decision.
- [x] ~~Should the copied text be marked so that clipboard-history tools and the shared clipboard
  between devices skip it?~~ — **resolved in `clarify` (2026-12-17): no special marking.** The
  worklog is copied as ordinary plain text that pastes everywhere; the exposure is named in the
  user guide and in §6.1. Resolved by the draft's author under the same standing instruction.
