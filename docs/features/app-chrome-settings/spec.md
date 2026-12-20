---
status: Draft
owner: "Andrii R"
reviewers: ["Tech Lead", "Security Lead"]
updated_at: "2026-12-19"
feature_size: "M"
---

# Spec — app-chrome-settings

> **Glossary:** [CONTEXT](./CONTEXT.md) — feature-scoped. Settings window, rhythm settings and
> behaviour toggles are canonical in `docs/features/settings-presets/CONTEXT.md`; recent-task history
> and the post-session note in `docs/features/session-flow/CONTEXT.md`; the live snapshot and the
> restore in `docs/features/session-persistence/CONTEXT.md`; "stored data not reachable this launch" is
> defined in this feature's CONTEXT.
> **Reference module / docs / channels used:** `focusbar_v1_plan.md` §3.1 (F12, F13), §5 (R7, R9,
> R17–R19), §6 (N1, N5), §9 · `ROADMAP.md` Month 6 · `docs/architecture-map.md` ·
> `docs/features/settings-presets/spec.md` §3 (where these settings were deferred, and why reset
> was kept apart) · `App/FocusBar/MenuBar/TitleFormatter.swift` (today's menu-bar title: a per-state
> symbol and the time) · `App/FocusBar/MenuBar/MenuBarController.swift` (`syncTitle` — what
> assistive technology is told today) · `App/FocusBar/Session/SessionController.swift` (which
> controls each state offers; Stop is offered in every running state) ·
> `Packages/FocusData/Sources/FocusData/Schema/` (every kind of record the app stores) ·
> `App/FocusBar/Popover/NotePromptModel.swift` (the note-prompt bookkeeping kept outside the store).

## 1. Context

**What we're solving.** FocusBar presents itself in exactly one way: a menu-bar item showing a
state symbol and the time, no Dock icon, never started by the system. An Engineer who wants the
timer running from the moment they log in has to remember to start it every morning, and the
first focus of the day is the one most often forgotten. An Engineer whose menu bar is crowded, or
whose MacBook's notch hides items, cannot make the item narrower, and with no Dock icon has no
other way to find the app. And an Engineer who wants to start over — after trying the app out,
before handing the Mac on, or after a day of test sessions — has no way to clear what FocusBar has
recorded short of finding its storage on disk.

**Why now.** These are the last settings `focusbar_v1_plan.md` commits to for v1 (F12, F13; R9,
R18, R19), and Month 6 of `ROADMAP.md` is the `v1.0.0` launch. `settings-presets` deferred all of
them in its §3, and kept "reset local data" apart on purpose: "the one destructive operation in the
product deserves its own criteria and its own review pass". The later Month 6 slices — first-run
onboarding offers open at login, and global hotkeys start sessions without the menu bar — build on
the settings this feature adds.

**The committed approach.** Add one "App" section to the existing settings window with three
controls — open at login, show Dock icon, menu-bar title format — and, set apart at the bottom, a
"Reset local data…" action. Each setting applies at once, while a session runs, and is remembered
across relaunch; open at login always shows the state macOS reports, including the state in which
macOS waits for the Engineer's approval. Reset asks first, naming what will be removed with real
counts, and is refused while a session is in progress. Two inputs shaped this. The competitive
scan (thin: one product's settings verified from its own documentation, two from store pages, two
from search snippets only) found no product that shows the approval-needed state of open at login,
and none that documents a confirmed wipe of history, notes and settings that refuses during a
running timer; the one product documented in detail resets history and settings separately and
lets a reset run mid-session. The failure-mode pass found nine ways this goes wrong; the five that
reshaped the draft are a reflexive confirmation destroying months of history (hence the counts, the
safe default and no confirm-on-Return), a session starting while the confirmation is open (hence
the check repeated at the moment of confirming), staged rhythm edits written back over a reset
(hence AC-15), a store that could not be opened making a reset look complete while the history on
disk survives (hence AC-14), and the menu-bar item hidden behind the notch with no Dock icon (hence
US-05).

**Traceability.** `focusbar_v1_plan.md` F12 ("Settings … launch-at-login, show/hide Dock icon,
menu bar format, reset local data"), F13 and R18 ("Launch-at-login … user-toggleable"), R9 ("Dock
icon show/hide toggle (LSUIElement behavior configurable at runtime)"), R19 ("'Reset local data'
wipes sessions/settings with a confirm step"), R7 (overtime "visibly distinct"), N1 ("never lose a
session"), N5 (menu bar usable with VoiceOver).

The owner's only input to this run is the instruction to proceed with Month 6 (2026-12-19). Every
decision below was taken by the author of this draft without asking, under the owner's standing
instruction of 2026-12-17 to take the recommended option. They are recorded here so that none of
them reads as an owner decision; any of them can be reopened:

- Month 6 is split into four slices — this one, global hotkeys, first-run onboarding, release
  packaging — and this one goes first because the onboarding slice reuses its settings. Release
  packaging needs the owner's Apple Developer account and cannot be done by the author.
- The three formats are icon and time (today's look, default), time only, and icon only (AC-07). A
  minutes-only format, offered by one competitor for crowded menu bars, is not included (§8).
- Time only gives up the phase symbol for width: focus, break and paused then look alike in the
  menu bar, and only overtime (its signed time) and rest (its "Ready") stay distinct. The option says
  so where it is chosen. Keeping a phase marker would make it no longer "time only"; the cost is
  counted by §7's "State misread" KPI.
- What assistive technology announces for the menu-bar item gains the phase — today it announces
  the time alone — and is the same in every format (AC-08), so no format choice costs a VoiceOver
  user anything.
- Open at login and the Dock icon are both off by default, keeping today's behaviour for anyone who
  never opens the section.
- Clicking the Dock icon, and opening FocusBar again from Finder, Launchpad or Spotlight while it
  runs, both bring the settings window forward (AC-06, AC-17) — the one window that always exists to
  show, and the place every setting can be changed back.
- Reset is refused during a session in progress and allowed while resting between segments; the
  way out is the Stop control every running state already offers (AC-11).
- Reset also turns open at login off, because a first-launch state that still opens at login is not
  a first launch; macOS refusing that one step is reported on its own and does not undo the reset
  (AC-16).
- Reset returns FocusBar to its first-launch state without a relaunch (AC-09).
- Reset is unavailable for the rest of a launch in which the stored data could not be opened (AC-14).
- Every tightening made in `clarify` (2026-12-19) — ten findings — was resolved the same way. The
  ones that change what the Engineer sees: open at login is turned off only after the local data is
  gone, so a failed reset leaves it alone (AC-13); icon only also says what it hides (AC-07);
  switching to FocusBar with the app switcher when no window is open brings the settings window
  forward (AC-06); starting FocusBar never opens a window or takes focus, whatever the Dock setting
  (AC-06b); the reset confirmation shows each count even when zero, and a reset leaves the timer idle
  (AC-09); an open settings window shows the first-launch values the moment a reset finishes (AC-15);
  a reset never moves the menu-bar item (CONTEXT, "Local data").

## 2. Goals

- The Engineer can make FocusBar part of the Mac's routine — there at login, findable in the Dock
  and app switcher if they want it, and as narrow in the menu bar as their screen needs — without
  ever losing sight of overtime, and with each narrower format saying plainly what it gives up.
- Every setting FocusBar shows matches what is actually in effect; where the truth lives in macOS,
  FocusBar reports macOS's answer rather than the Engineer's last wish.
- The Engineer can return FocusBar to a clean first launch on purpose, and cannot do it by
  accident, halfway, or underneath a running session.

## 3. Non-goals

- **No hiding the menu-bar item.** The item is always shown in this feature. Hiding it is the
  first-run onboarding slice's "show in menu bar" toggle (R22), which must also answer how the
  Engineer then reaches the app; doing it here would ship that risk without that answer.
- **No custom format text and no colour options.** The three formats are fixed; a template or
  colour picker multiplies the states the accessibility rule (AC-08) must hold for.
- **No partial reset.** Clearing only history, or only settings, is not offered: one destructive
  action with one rule is easier to make safe. Clearing recent-task history alone already exists
  (`session-flow`) and stays as it is.
- **No undo and no backup before reset.** A removed record cannot be brought back, and FocusBar
  does not keep a copy; the confirmation is the safeguard. Exporting history first is a later
  release's export feature.
- **No secure erasure.** Reset removes FocusBar's records so that FocusBar can no longer show them;
  it does not overwrite the disk blocks they occupied. The Mac's own disk encryption is the
  protection for a Mac changing hands.
- **No engine API changes.** The timer engine's frozen public contract is untouched; returning to
  idle uses the stop the engine already offers.

## 4. User stories

### US-01: Have FocusBar open at login

**As an** Engineer
**I want** to choose whether macOS opens FocusBar when I log in, and to see whether it really will
**So that** the timer is there for the first focus of the day without my having to remember it

### US-02: Show FocusBar in the Dock

**As an** Engineer
**I want** to choose whether FocusBar also appears in the Dock and the app switcher
**So that** I can reach it the way I reach my other apps, not only through the menu bar

### US-03: Choose what the menu bar shows

**As an** Engineer
**I want** to choose between the icon and the time, the time only, or the icon only
**So that** FocusBar fits a crowded menu bar without my losing sight of the timer's state

### US-04: Reset FocusBar's local data

**As an** Engineer
**I want** to remove everything FocusBar has stored and return it to a first launch, after
confirming that I mean it
**So that** I can start over cleanly, knowing nothing I recorded is left in the app

### US-05: Reach FocusBar when its menu-bar item cannot be seen

**As an** Engineer
**I want** a way to bring FocusBar forward that does not depend on seeing its menu-bar item
**So that** a crowded menu bar or the notch never leaves the running app out of reach

## 5. Acceptance criteria

### AC-01 (US-01) — happy path

**Given** an Engineer whose FocusBar is not set to open at login
**When** the Engineer turns open at login on in the settings window
**Then** macOS opens FocusBar at the Engineer's next login, the setting shows on, and it still
shows on after FocusBar is quit and opened again; turning it off reverses all three

### AC-02 (US-01) — authorization

**Given** an Engineer who turns open at login on, and macOS requires the Engineer's approval before
it will open FocusBar at login
**When** the settings window shows the setting
**Then** it shows the approval-needed state — not on — explains in plain language that macOS is
waiting for the Engineer's approval, and offers an action that opens the place in System Settings
where the Engineer gives it; once the Engineer approves there, the settings window shows on the
next time it is shown

### AC-03 (US-01) — error

**Given** an Engineer who turns open at login on or off
**When** macOS does not accept the change
**Then** the setting shows the state macOS reports, the Engineer is told in plain language that
macOS did not accept the change, and no other setting changes

### AC-04 (US-01) — cross-context

**Given** an Engineer who changed FocusBar's login setting in System Settings while FocusBar was
running
**When** the Engineer opens the settings window, brings an open one forward, or returns to FocusBar
from another app while the window is open
**Then** the setting shows the state macOS now reports, never the state FocusBar showed before; any
report other than on or approval needed is shown as off

### AC-05 (US-02) — happy path

**Given** an Engineer with the settings window open and the Dock icon off
**When** the Engineer turns the Dock icon on
**Then** FocusBar appears in the Dock and the app switcher within one second, the settings window
stays open and in front, a running session carries on undisturbed, and the setting is still on
after FocusBar is quit and opened again; turning it off removes FocusBar from the Dock and the app
switcher the same way, with the settings window still open and in front

### AC-06 (US-02, US-05) — happy path

**Given** an Engineer with the Dock icon on
**When** the Engineer clicks FocusBar's Dock icon, or switches to FocusBar with the app switcher
while no FocusBar window is open
**Then** the settings window opens, or comes to the front if it is already open

### AC-06b (US-02, US-01) — happy path

**Given** an Engineer with the Dock icon on, whether or not open at login is on
**When** FocusBar starts — at login or when the Engineer opens it while it is not running
**Then** FocusBar's Dock icon appears, no window opens and FocusBar does not take the Engineer's
focus away from the app they are using, exactly as starting with the Dock icon off shows nothing
but the menu-bar item

> Narrowed by `first-run-onboarding` (2026-12-20, AC-01 and AC-06 there): on a first launch the
> welcome opens and takes the keyboard focus; every other launch keeps this rule unchanged.

### AC-07 (US-03) — happy path

**Given** an Engineer in any timer state, including a session in progress
**When** the Engineer chooses icon and time, time only, or icon only
**Then** the menu-bar item shows the chosen format within one second — icon and time as today,
time only without the state symbol, icon only without the time — the timer itself is unaffected,
and the choice is still in effect after FocusBar is quit and opened again; where the Engineer
chooses, time only is described as hiding which phase is running and icon only as hiding the time

### AC-08 (US-03) — domain invariant

**Given** an Engineer using any of the three formats
**When** a focus runs past zero into overtime
**Then** the menu-bar item shows that it is overtime and not a countdown in a way that does not
rely on colour — a signed time in the two formats that show the time, the overtime symbol in icon
only — and assistive technology announces the item's phase (ready, focus, overtime, break or
paused) together with its time, identically whichever format is chosen

### AC-09 (US-04) — happy path

**Given** an Engineer with no session in progress and stored history, notes and changed settings
**When** the Engineer chooses "Reset local data…" in the settings window
**Then** FocusBar asks for confirmation, naming what will be removed — the number of recorded
sessions, of notes and of recent task names, each shown even when it is zero, and every setting —
stating that it cannot be undone, with
cancelling as the default choice so that pressing Return alone does not confirm; and when the
Engineer confirms, all local data is removed and, without being quit and opened again, FocusBar is
in its first-launch state: the default preset's rhythm, every preference at its default, an empty
Today view, no recent task names, the timer idle, open at login off, no Dock icon, and the default
menu-bar format; the action is offered even when nothing has been recorded, since settings may
still have been changed

### AC-10 (US-04) — happy path

**Given** an Engineer who has been asked to confirm a reset
**When** the Engineer cancels, or closes the confirmation without confirming
**Then** nothing is removed and no setting changes

### AC-11 (US-04) — domain invariant

**Given** an Engineer with a session in progress — a focus, overtime, a break, or a paused segment
**When** the Engineer chooses "Reset local data…"
**Then** FocusBar refuses before asking for confirmation, names the rule plainly — local data cannot
be reset while a session is in progress — and tells the Engineer to stop the session first; resting
between segments and idle are not a session in progress, and a reset from rest also clears the
position in the cycle towards the long break

### AC-12 (US-04) — domain invariant (concurrent)

**Given** an Engineer looking at the reset confirmation
**When** a session starts before the Engineer confirms — by automatic start, a notification action
or any other control
**Then** if a session is in progress at the moment the Engineer confirms, the reset is refused with
the same explanation as AC-11 and nothing is removed; a session that started and was recorded while
the confirmation was open is removed with everything else if nothing is in progress at that moment;
and from the moment the Engineer confirms until the reset has finished, no session can start

### AC-13 (US-04) — error

**Given** an Engineer who confirms a reset
**When** FocusBar cannot remove all of the stored data
**Then** nothing is removed — every session, note and setting is as it was, and open at login is
left as it was too, since it is turned off only once the local data is gone — and the Engineer is
told in plain language that the reset did not happen and that their data is unchanged

### AC-14 (US-04) — cross-context

**Given** an Engineer in a launch in which FocusBar could not open its stored data and is running
on this launch's data only
**When** the Engineer chooses "Reset local data…"
**Then** FocusBar refuses before asking for confirmation and explains that it cannot reach its
stored data in this launch, so it cannot remove it, and that quitting and opening FocusBar again
may let it; it never reports a reset of data it could not reach

### AC-15 (US-04) — cross-context

**Given** an Engineer who has edited rhythm values in the settings window and not yet closed it
**When** the Engineer resets local data and then closes the settings window
**Then** the open window shows the first-launch values as soon as the reset finishes, the edits
made before the reset are discarded and the rhythm remains the default preset's; edits made in the
same window after the reset are kept on closing it, as any edit is

### AC-16 (US-04, US-01) — cross-context

**Given** an Engineer whose FocusBar is set to open at login
**When** the Engineer resets local data and macOS does not accept turning open at login off
**Then** the reset of local data still stands, and the Engineer is told separately that FocusBar is
still set to open at login and where in System Settings to turn it off; the setting shows the state
macOS reports

### AC-17 (US-05) — cross-context

**Given** an Engineer with FocusBar running, with or without the Dock icon, whose menu-bar item may
be hidden from view
**When** the Engineer opens FocusBar again from Finder, Launchpad or Spotlight
**Then** the settings window opens, or comes to the front if it is already open, and a running
session carries on undisturbed

## 6. Non-functional requirements

| Aspect | Target | Measurement |
|---|---|---|
| Format change visible in the menu bar (AC-07) | ≤ 1 s from the choice | test with an injected clock, checking the title the item is given |
| Dock icon switch applied (AC-05) | the app's presentation changed before control returns from the choice, 0 failures | in-suite test reading the app's presentation mode on the CI runner |
| Dock icon visible in the Dock (AC-05) | ≤ 1 s from the choice | manual check in the running app — the test host cannot show the Dock; exempt from the footnote below and reported as unmeasured until run |
| Open-at-login state shown vs the system's report (AC-02–AC-04) | 0 mismatches over every state the system can report, on every showing of the window | test with a substitute for the system's login service |
| Reset duration (AC-09) | ≤ 2 s p95 on an on-disk store of 10 000 sessions, 10 000 notes and 500 recent task names | in-process benchmark, one warm-up iteration then p95 over at least 20 iterations, on the CI runner |
| Reset completeness (AC-09) | 0 records of any stored kind, and 0 of the preferences FocusBar itself defines (CONTEXT, "Local data"), left after a reset, while what macOS remembers for the app on its own is untouched; the check enumerates every stored kind of the current schema, so a kind added later fails it until reset covers it | test against an on-disk store holding at least one record of every kind |
| Reset atomicity (AC-13) | 0 records removed and 0 preferences changed — inside or outside the store — when the removal fails partway | test with a store that fails the write, checking the store and every preference outside it |
| Accessibility parity (AC-08) | identical announced label and value across the three formats for every timer state | unit test over the state × format matrix |
| Work added to opening the popover | 0 additional reads of stored data and 0 system login-service queries | test with counting doubles around the popover-open path |

> The latency rows follow `today-worklog`'s convention: measured inside the suite the gate runs,
> on the CI runner; a figure taken on a developer machine is reported as such and does not close
> the row.

## 6.1 Security / privacy

- **Data classification:** Confidential — unchanged: focus intents and notes may name projects or
  clients. This feature stores two new non-sensitive preferences (Dock icon, menu-bar format); open
  at login is held by macOS.
- **Personal data touched:** No new personal data. Reset removes all of it.
- **AuthZ/AuthN impact:** None new. Single user, same App Sandbox container. macOS's approval of
  login items is the one external permission, and FocusBar only reports it (AC-02).
- **Abuse cases:**
  - Months of history destroyed by a reflexive confirmation: the confirmation names counts, says it
    cannot be undone, and makes cancelling the default; Return alone never confirms (AC-09).
  - A reset racing a session that starts underneath it: the rule is checked again at the moment of
    confirming (AC-12).
  - A reset that only appears complete — data on disk surviving a launch that could not open it, or
    staged edits written back afterwards: refused (AC-14) and discarded (AC-15).
  - A login item the Engineer believes is off but is still on: the window shows macOS's state every
    time (AC-04), and a reset that cannot turn it off says so (AC-16).
  - Someone else at the unlocked Mac resetting the data: not defended — the Mac's login is the
    boundary, as for every other action in a single-user local app.
- **Security review:** N/A — no new authorization boundary, no network, no new personal data; the
  destructive path is covered by AC-09 to AC-16 and by the review pass `settings-presets` §3 asked
  for.

## 7. Metrics / KPIs

All four are measured from a dogfood log over 14 consecutive days of daily use after the feature is
merged, the same plan as `today-worklog` §7; the equivalent windows for `v0.4.0` and `v0.5.0` have
not been run, so this one is a carried debt from the start and is reported as "not run" rather than
met until it is.

- **Opens at login** — baseline: 0 of 10 working days (no such setting); target: FocusBar is
  running after login on at least 9 of 10 working days with the setting on.
- **Unreachable app** — baseline: not logged; target: 0 log entries of "FocusBar was running and I
  could not get to it".
- **Unintended resets** — baseline: 0 (no reset exists); target: 0 log entries of a reset the
  Engineer did not mean.
- **State misread from the menu bar** — baseline: not logged; target: 0 log entries of "I did not
  notice I was in overtime or on a break" in a format other than icon and time.

## 8. Open questions

- [x] Does a reset bring first-run onboarding back? Default now: yes — AC-09's "first-launch state"
  includes it once onboarding exists. Closed by `first-run-onboarding` AC-10 (2026-12-20): yes, at
  once, without waiting for the next launch. — owner: Andrii R (default taken by the author under the standing instruction), due: `specify` of
  `first-run-onboarding`
- [ ] Should a minutes-only format be offered for crowded menu bars? Default now: no — the three
  formats of AC-07; revisit with the dogfood log's "State misread" and "Unreachable app" entries. —
  owner: Andrii R (default taken by the author under the standing instruction), due: `specify` of Month 7 (`v1.1.0`)
- [x] Which setting does onboarding write when it offers open at login — the same one this feature
  shows? Default now: the same one, so AC-04 holds whichever surface changed it. Closed by
  `first-run-onboarding` AC-05 (2026-12-20): the same one. — owner: Andrii R (default taken by the author under the standing instruction), due: `specify` of `first-run-onboarding`
