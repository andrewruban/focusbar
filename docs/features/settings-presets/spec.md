---
status: Draft
owner: "Andrii R"
reviewers: ["Tech Lead", "Security Lead"]
updated_at: "2026-08-25"
feature_size: "M"
---

# Spec — settings-presets

> **Glossary:** [CONTEXT](./CONTEXT.md) — feature-scoped; project-wide engine terms are canonical in
> `docs/features/timer-core/contracts/public-api.md`, persistence terms in
> `docs/features/session-persistence/CONTEXT.md`.
> **Reference module / docs / channels used:** `focusbar_v1_plan.md` §5 (F3, F4, F5, F12, R10, R17–R19)
> · `ROADMAP.md` Month 3 · `docs/architecture-map.md` · `docs/features/timer-core/contracts/public-api.md`
> (the frozen engine contract) · `docs/features/session-persistence/spec.md` · `reports/part2/exports/full-report.md` §11
> · the shipped seam `AppSettings.mvpDefaults(focusDuration:)` in the app's `SessionController`.

## 1. Context

**What we're solving.** The Engineer's working rhythm is hardcoded and amnesiac. Every launch of
FocusBar offers the same fixed shape — a five-minute short break, a fifteen-minute long break, a long
break after four focuses, overtime on, auto-start off — assembled fresh in memory from a defaults
helper, with only the focus length pickable and even that discarded the moment the session ends. There
is no way to say "today I'm working in short sprints" and no way to make any preference stick. The
Engineer who wants a 50/10 deep-work rhythm has to accept whatever the app was compiled with.

**Why now.** Month 2 made *sessions* durable — a running focus now survives quit, crash, and sleep.
That left settings as the last piece of state that still evaporates, and the contrast is now the
obvious complaint: the app faithfully remembers a focus it was in the middle of, then forgets the
rhythm the Engineer chose to run it in. The engine has anticipated this from the start — its settings
value has always been documented as *consumed, not owned*, with editing, validating and persisting it
explicitly assigned to "a separate settings module". This feature is that module, and it is the
Month 3 milestone on the roadmap.

**The committed approach.** Ship three immutable, named rhythm presets — Deep Work (the default),
Classic, and Sprint — plus durable rhythm settings the Engineer can tune to their own numbers, with
two behaviour toggles that stay independent of the preset. A change never alters a segment already
running: it takes effect at the next segment, and **the app says so out loud**. A duration picked
before starting one focus applies to that focus alone and never rewrites the stored rhythm.

**Traceability.** Competitive research across comparable focus timers found the market split between
free-form duration fields and fully user-authored profiles; the "apply on the next session, not the
running one" rule has real precedent but is **always silent** — no product surveyed marks that a
running session differs from the saved configuration. Curated presets plus a one-shot override plus an
explicit statement of when a change lands is therefore the open wedge, and the visible statement is a
deliberate product decision rather than a UI nicety. A failure-mode review against the shipped code
confirmed three constraints that shaped the criteria below: an override handed to the engine at start
becomes the whole cycle's rhythm unless the app immediately restores the stored values; the auto-start
toggle is the one setting the engine reads live rather than freezing at segment entry, so it lands
sooner than the others and must not be described as if it behaved the same; and when the store's
first-ever schema change fails, the Engineer *is* warned, but with the wrong message — the existing
warning says the current session may not be saved, when the truth is that the history could not be
opened and has not been discarded. The gap is misattribution, not silence.

One requirement is deliberately refined rather than met as written. The v1 plan asks that settings
"apply live"; because the engine freezes five of the six values when a segment begins, applying a
duration change to a segment already counting is not possible without reopening the frozen engine
contract. This spec therefore reads "apply live" as **taking effect at the next segment without a
restart**, with the auto-start toggle landing sooner, and makes that timing visible rather than leaving
the Engineer to infer it.

## 2. Goals

- The Engineer can move between working rhythms in one action and the choice survives quitting the app.
- The Engineer can tune any rhythm to their own numbers and always has a labelled way back to a
  known-good one.
- When a rhythm changes, the Engineer can tell without experimenting which session it affects and which
  values the session in front of them is actually running on.
- A rhythm that cannot be saved, or a history that cannot be opened, is reported rather than silently
  presented as a working, empty app.

## 3. Non-goals

- **No focus-intent capture or recent-task autocomplete** — a per-session text field with its own capped
  history is a separate data concern; it moves to Month 4 alongside the post-session note, which is its
  natural pair.
- **No preset builder and no user-named profiles** — exactly three presets ship, matching the v1 plan;
  a custom-preset builder is an explicitly deferred feature.
- **No app-chrome or notification settings** — launch-at-login, Dock-icon visibility, menu-bar format,
  notification and sound preferences are out of scope, keeping every setting in this feature governed by
  one consistent rule about when it takes effect.
- **No "reset local data"** — the one destructive operation in the product deserves its own criteria and
  its own review pass, and bundling it here would put session history at risk inside a settings feature.

## 4. User stories

### US-01: Switch working rhythm in one action

**As an** Engineer
**I want** to pick a named rhythm rather than type four numbers
**So that** I can change how I'm working without stopping to design it

### US-02: Keep my rhythm across restarts

**As an** Engineer
**I want** the rhythm I chose to still be there after I quit and reopen the app
**So that** I set it once instead of every morning

### US-03: Tune a rhythm to my own numbers

**As an** Engineer
**I want** to adjust the individual durations and the long-break threshold
**So that** the app fits how I actually work rather than how a preset assumes I do

### US-04: Return to a known-good rhythm

**As an** Engineer
**I want** an obvious way back to a named preset after I've changed things
**So that** experimenting with my settings is never a one-way door

### US-05: Run one focus at a different length

**As an** Engineer
**I want** to start a single focus of an unusual length without changing my defaults
**So that** a one-off long push doesn't quietly become my new normal

### US-06: Know when a change takes effect

**As an** Engineer
**I want** to be told which session a change applies to, and what the running session is using
**So that** I don't conclude the setting is broken when it is merely queued

### US-07: Be told when something couldn't be saved or opened

**As an** Engineer
**I want** a plain message when my rhythm can't be stored or my history can't be read
**So that** I never mistake a failure for "the app is fine and empty"

### US-08: Change how the timer behaves, independently of rhythm

**As an** Engineer
**I want** to turn overtime counting and automatic start of the next segment on or off without those
choices being bound to a rhythm
**So that** picking a different rhythm never silently changes how the timer behaves

## 5. Acceptance criteria

### AC-01 (US-01, US-08) — happy path

**Given** an Engineer with no session running
**When** the Engineer selects a named preset
**Then** the system adopts that preset's four rhythm numbers immediately, shows that preset as the
active one, and leaves the overtime and auto-start toggles exactly as they were. Selecting a preset is
always available, including while a session is running — AC-06 governs that case, since adopting a
preset's four numbers is the same kind of change as editing them by hand

### AC-01b (US-01) — happy path (opening the settings surface)

**Given** an Engineer using FocusBar with no window currently visible — the app has no Dock icon and no
main window
**When** the Engineer invokes the settings command
**Then** a single settings window opens and takes keyboard focus, ready for the Engineer to type into
it; invoking the command again while it is already open brings that same window forward rather than
opening a second one, and closing it returns the app to ordinary menu-bar-only operation with any
commit-on-close edits already in force

### AC-02 (US-02) — happy path

**Given** an Engineer who has chosen a rhythm and quit the app
**When** the Engineer opens FocusBar again
**Then** the system offers the same rhythm and the same toggle states that were in force when it closed,
with no re-entry required

### AC-03 (US-03) — error path

**Given** an Engineer editing a duration in the settings window
**When** the Engineer enters an empty, zero, negative, non-numeric or non-finite value
**Then** the system refuses the value inline, explains in plain language that a positive length is
required, and keeps the previously stored rhythm intact — a duration is never rejected for merely being
large, only for being non-positive, matching the picker `menu-bar-mvp` already ships; fractional minutes
are accepted, same as that picker. The one exception is a crash-safety ceiling far past any realistic
rhythm (`Duration.seconds(_:)`'s own overflow point): a value past it is refused with its own distinct
message, never the "a positive length is required" one, since that value genuinely is positive
(review round 2, G9)

### AC-04 (US-03) — domain invariant violation

**Given** an Engineer editing the number of focuses before a long break
**When** the Engineer enters a value below one
**Then** the system blocks it and states plainly that at least one focus must precede a long break —
naming the rule rather than silently clamping, because a threshold of zero would make every break a long
one. The threshold is a whole number with no upper bound — only "at least one" is enforced, mirroring the
durations' floor-only validation. As with AC-03, the one exception is a crash-safety ceiling far past any
realistic count (`Int`'s own range): a value past it is refused with its own distinct message, never the
"at least one focus" one, since that value genuinely is at least one; a value that parses but is not a
whole number (e.g. typed in scientific notation with a fractional component) gets a third, equally
distinct message naming that rule instead (review round 8, R8-6; round 9, R9-3; round 10, R10-1; round
11, R11-3 — amended here the same way AC-03 was amended in round 2, G9: the code's ceiling has existed
since round 8, this text never caught up)

### AC-04b (US-03) — domain invariant (a corrupted stored value is never latched)

**Given** a rhythm value read back from durable storage at launch that fails the same rule the settings
window enforces on input — non-positive, non-finite, or a threshold below one
**Then** the system falls back to Deep Work's number for **just the invalid field(s)** — every other
stored field, and both behaviour toggles, are offered back exactly as stored — shows a notice explaining
that part of the saved rhythm could not be used, and never carries the corrupted value into a running
segment. The same floor-only validation applies whether the value came from the Engineer's typing or
from storage. A launch READ that fails outright (nothing could be read at all, as opposed to one or more
fields failing validation) is a different fault with a different truth: nothing was preserved because
nothing was read, so the notice must say so distinctly rather than reuse "part of" (review round 3, H4;
amended the same way AC-03 was amended for the overflow ceiling — the code's per-field behavior was
correct, the text was stale)

### AC-05 (US-04) — happy path

**Given** an Engineer whose rhythm numbers match no preset and is therefore shown as Custom
**When** the Engineer selects a named preset
**Then** the system replaces all four rhythm numbers with that preset's, and the Engineer is shown as
being on that preset

### AC-06 (US-06) — cross-context (the engine owns the running segment)

**Given** an Engineer with a focus already running
**When** the Engineer changes any rhythm duration, the long-break threshold, or the overtime toggle —
whether by hand or by **selecting a different named preset**, which changes the same four numbers at
once — all five sit in the same frozen-at-entry group the engine latches when a segment begins
**Then** the running segment continues to completion on the values it started with, the change is stated
as applying from the next segment, and the completed-session record written for that segment reflects
the values it actually ran on

### AC-07 (US-08) — domain invariant (auto-start is stated distinctly)

**Given** an Engineer with a session running
**When** the Engineer changes the auto-start toggle
**Then** the system applies it at the next boundary where the timer would carry itself into the following
segment — a focus running out with overtime off, the Engineer finishing an overtime, or a break running
out — which is sooner than a duration change, and the settings window describes that timing distinctly
rather than repeating the next-segment wording. Ending a focus early, converting to a break, and
reopening the app are explicitly **not** such boundaries. Ending a focus early and reopening the app
both leave the session resting, waiting for the Engineer regardless of the toggle; converting to a
break opens the break the Engineer explicitly asked for, not one auto-start chose — the session is not
resting, but the toggle still played no part in what happened, so this is not the "sooner than a
duration change" case either (amended, review round 8, R8-7: the engine opens the break immediately on
`convertToBreak`, so "the session rests" was true of only two of the three cases)

### AC-08 (US-05) — domain invariant (a one-shot override stays one-shot)

**Given** an Engineer whose stored rhythm has a 50-minute focus
**When** the Engineer starts a single focus at a different length using the pre-start picker
**Then** that length applies to that focus only; **every later segment in the same cycle uses the stored
rhythm**, the stored rhythm itself is unchanged, and the next focus is offered the stored focus duration
again. The completed-session record for the overridden focus correctly reports the overridden length as
what was planned — it is what the Engineer chose for that focus — but no *subsequent* record may inherit
it

### AC-09 (US-06) — cross-context edge (a session restored across a rhythm change)

**Given** an Engineer who changed rhythm while a session was interrupted — quit mid-focus, or the app
closed — and then reopens FocusBar
**When** the interrupted session is restored
**Then** it continues on the durations and long-break threshold it began with, and the Engineer is shown
which of those the restored session is running on wherever they differ from the stored rhythm. The
auto-start toggle is **not** among them — it was never frozen into the interrupted session, so the
stored value governs, and the display must not list it as a value the restored session is "running on"

### AC-10 (US-07) — error path (the rhythm cannot be stored)

**Given** an Engineer changing a setting while the underlying storage refuses writes
**When** the change cannot be made durable
**Then** the system tells the Engineer plainly that the rhythm was not saved, and this message is
distinguishable from a warning that the current *session* is unprotected — a settings failure must never
be read as session loss, nor mask one

### AC-11 (US-07) — error path (history cannot be opened)

**Given** an Engineer upgrading with existing session history on disk
**When** the stored history cannot be opened or brought up to date on launch
**Then** the system reports **that the history could not be opened and has not been discarded** — a
message distinct from the existing warning that the current session may not be saved, which is what the
Engineer is shown today and which misattributes a history-access failure to session durability. The app
does not block: a focus can still be started and the rhythm can still be edited, running in memory for
that launch exactly as AC-10 already lets a session continue after a failed write — nothing new is
durable until a future launch opens the store successfully

### AC-12 (US-02) — authorization / access boundary

**Given** an Engineer's stored rhythm on a shared Mac
**When** any other account, application, or process on the machine attempts to read it
**Then** the rhythm is unreadable to them — it lives in the **same durable store, behind the same App
Sandbox container, that already holds the Engineer's session history** since `session-persistence`; this
feature adds no second storage location and no separate access boundary, is never placed in a shared or
user-visible location, and is never transmitted off the device

## 6. Non-functional requirements

| Aspect | Target | Measurement |
|---|---|---|
| Latency p95 — save a rhythm change | ≤ 50 ms | benchmark over ≥100 iterations, same harness as the Month 2 write benchmark |
| Latency p95 — load the rhythm at launch | ≤ 50 ms | store-level benchmark, ≥100 iterations against an already-open on-disk store (`SettingsWriteLatencyBenchmarkTests.loadLatency`) — measures `SettingsStore.loadSettings()` itself, not the launch path through container open (that boundary is the SEPARATE row below); reworded to the actual measured boundary (review round 5, NEW-7) |
| Launch to correct menu-bar state, store holding ≥1000 records, **including** opening and bringing the store up to date | ≤ 500 ms | benchmark on the real launch path — the measurement boundary must include store opening, closing the Month 2 gap where it sat outside the budget |
| Bringing an existing ≥1000-record store up to date on first launch after upgrade | ≤ 2000 ms, or reported as a failure | one-off upgrade benchmark against a seeded store — **honestly, this budget is enforced by the benchmark only** (review round 3, H10): a migration that overruns the budget but completes is not itself detected or reported, only measured after the fact. Since fix 2026-12-19-store-open-unbounded an open still unfinished after 10 s is reported (AC-11) and launch carries on; before it, the open had no bound at all. Tracked in `sad.md` §11 |
| Writes caused by a timer tick | 0 | asserted in tests, unchanged from Month 2 |
| Settings window first paint | ≤ 200 ms from invocation | **unmeasured** — neither "the reference machine" nor "invocation" (⌘, keypress vs. window-controller init) is pinned yet; `design`/`tasks` must fix both before this row can be measured |
| Accessibility | every control reachable and operable by keyboard alone, and labelled for VoiceOver | **unmeasured** — no pass checklist exists yet; `design`/`tasks` must define one before this row can be measured |

## 6.1 Security / privacy

- **Data classification:** internal — a rhythm preference reveals working habits but contains no
  identity, credentials, or third-party data.
- **Personal data touched:** none new. The four rhythm numbers and two booleans are preferences, not
  personal data; no name, account, or free text is added by this feature.
- **AuthZ/AuthN impact:** none — FocusBar has a single local human role and no login. The only boundary
  is the operating system's per-account, per-application isolation, which this feature inherits **by
  design** rather than by accident: rhythm settings are stored in the same durable store, behind the same
  App Sandbox container, as the session history `session-persistence` already protects. No second store,
  no second boundary, no separate entitlement.
- **Abuse cases:**
  - Another local account reads the rhythm: denied by per-account isolation — the file is not reachable
    from another account's context.
  - Another application on the same account reads or tampers with the rhythm: denied by the app's own
    sandbox container; no shared or user-visible path is introduced.
  - Values leave the device: impossible by construction — the app makes no network calls, and this
    feature adds none.
  - A hostile value in storage drives the timer to a nonsensical state: settings read back from storage
    are validated on the way in, exactly as values typed by the Engineer are, and a rejected value falls
    back to the default rhythm with a notice rather than being latched.
- **Security review:** N/A — no new authorization boundary, no new personal data, no new external
  interface. The one new consideration (validating values read back from storage) is covered by AC-03,
  AC-04, and the abuse case above.

## 7. Metrics / KPIs

- **Settings that fail to stick** — baseline: not measurable today (nothing persists); target: 0
  self-reported cases of a rhythm or toggle not surviving a restart across ≥7 consecutive days of daily
  use logged before the `v0.3.0` tag.
- **Restore-and-rhythm scenario matrix** — baseline: 0 scenarios covered; target: 100% pass across every
  timer state × interrupted/not × rhythm-changed-while-closed combination. **Measured status (review
  2026-08-22, F17):** the interrupted half is the genuine full cross-product — 12/12 (6 states ×
  changed/unchanged), `SettingsRestoreMatrixTests`. The not-interrupted half currently only exercises
  `.focus` — 1 of 6 states — via `SessionControllerSettingsForwardingTests` /
  `SessionControllerRestoredDifferencesTests`; broadening it to the other five states is open work, not
  yet "100%".
- **"My change didn't apply" confusion** — baseline: unmeasured; target: 0 dogfood log entries where the
  Engineer expected a change to affect the running segment, confirming the visible statement of timing
  does its job.
- **Misattributed storage failures** — baseline: today a store that cannot be opened warns the Engineer
  that the *current session* may be unsaved, which is the wrong cause; target: 0 — every launch against
  a store that exists either shows that history or names the actual failure as a history-access failure.

## 8. Open questions

- [x] Does a failed settings write consume the same consecutive-failure budget that warns the Engineer
      their session is unprotected? Sharing it breaks the warning in both directions — a successful
      settings write resets the count and hides real session-write failures, while a failed one diverts
      wake-time realignment onto an in-memory anchor. Default now: settings failures are counted and
      surfaced separately from session-durability failures. — owner: Tech Lead, due: before `sdd:design`.
      **Closed** by ADR-0002 (review round 2, G16): `consecutiveSettingsWriteFailures` is fully
      independent of the session counter.
- [x] Where exactly does the "applies from the next segment" statement live, for both an in-progress
      edit (AC-06, AC-07) and a session restored across a rhythm change (AC-09) — the settings window,
      the popover, or both? Default now: an inline note in the settings window naming the values in
      force for the current segment, shown only while they differ; the popover is unchanged. — owner:
      PM, due: before `sdd:tasks`. **Closed** (review round 4, F21 — the default shipped and this was
      carried open past its due date): `SettingsView.timingNoteTexts` (`nextSegmentNote`/`nextBoundaryNote`)
      is exactly this — the popover carries no equivalent note.
- [x] Is Custom purely derived by comparing the four numbers, or is a marker stored? Default now: purely
      derived — nothing extra is stored, so a stored label can never disagree with the numbers. —
      owner: Tech Lead, due: before `sdd:data-model`. **Closed** by ADR-0003's typed-columns shape and
      `data-model.md`'s "What is deliberately not a stored entity" (review round 2, G16): no marker
      exists; `ActiveRhythm` is a pure computation.
- [ ] Does switching preset mid-cycle recompute whether the next break is long? Default now: yes — the
      threshold applies from the next segment like every other rhythm number. **Making progress toward a
      long break visible is explicitly NOT part of this feature** — it is the cycle-position display the
      v1 plan assigns to the menu-bar surface, and adding it here would be a third surface in a month
      that already carries a new window and the store's first migration. Accepted consequence: until
      that display ships, a long break appearing or disappearing after a preset switch will look
      arbitrary to the Engineer. — owner: PM, due: revisit when the cycle-position display is scheduled

- [x] `ROADMAP.md` Months 3 and 4 were amended in this pass to move focus-intent out of `v0.3.0`; the
      Month 4 entry now carries it as an addition rather than as part of its original scope. Confirm the
      amendment reads correctly before the month's work starts. — owner: Andrii R, due: before
      `sdd:tasks`. **Confirmed** (review round 2, G16): `ROADMAP.md`'s Month 3/4 sections read
      correctly as amended.
