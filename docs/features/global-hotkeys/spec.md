---
status: Draft
owner: "Andrii R"
reviewers: ["Tech Lead", "Security Lead"]
updated_at: "2026-12-20"
feature_size: "M"
---

# Spec — global-hotkeys

> **Glossary:** [CONTEXT](./CONTEXT.md) — feature-scoped. The Engineer and the engine terms are
> canonical in `docs/features/timer-core/CONTEXT.md`; focus intent, post-session note and the note
> prompt in `docs/features/session-flow/CONTEXT.md`; settings window in
> `docs/features/settings-presets/CONTEXT.md`; local data, reset local data and "stored data not
> reachable this launch" in `docs/features/app-chrome-settings/CONTEXT.md`.
> **Reference module / docs / channels used:** `focusbar_v1_plan.md` §3.1 (F15), §3.3 (remappable
> hotkeys deferred), §5 (R21), §9 and its forward note (App Sandbox, no Accessibility permission) ·
> `ROADMAP.md` Month 6 · `docs/architecture-map.md` (the `HotkeyManager` row) ·
> `App/FocusBar/Session/SessionController.swift` (`SessionAction.validActions` — which controls
> each state offers; `endEarly`; the session-start latch) · `App/FocusBar/Popover/ControlsView.swift`
> (the control labels) · `App/FocusBar/Popover/PopoverView.swift` (`focusPicker` — what the
> popover's start does with the typed task name) · `App/FocusBar/Notifications/NotificationManager.swift`
> (the permission request at the first focus start) · `docs/features/app-chrome-settings/spec.md`
> (reset local data, the settings window's App section).

## 1. Context

**What we're solving.** Every FocusBar command takes the pointer: open the popover from the menu
bar, find the control, click it. An Engineer deep in an editor or a terminal — the moment a
pomodoro timer exists for — has to leave the keyboard to start a focus, to pause it when a
colleague walks up, or to end it when the work is done. The cost is small each time and paid many
times a day, and it is paid exactly when the Engineer least wants to switch context; the usual
outcome is a focus never started, or a paused timer forgotten. When the menu-bar item is hidden
behind the notch, or the editor is full screen, the pointer route is longer still.

**Why now.** Global hotkeys are F15/R21 of `focusbar_v1_plan.md` — "System-wide hotkeys for start /
pause-resume and finish-session work while the app is unfocused. Ship sensible defaults; no
remapping UI in v1. Register cleanly and release on quit." — and Month 6 of `ROADMAP.md` is the
`v1.0.0` launch. This is the second of Month 6's four slices; `app-chrome-settings` shipped as
`v0.6.0`.

**The committed approach.** Two fixed global shortcuts, on by default and switched off together in
the settings window: start/pause (start a focus, pause, resume, start the next segment) and finish
(end a focus and record it). A shortcut only ever does what the popover offers in the current state.
Finishing takes a second press, so one stray keystroke cannot end a focus. Every press shows a brief
confirmation, also announced to assistive technology, that says what happened or why nothing did.
FocusBar asks for no macOS permission and never sees any key press but its own two combinations.
The settings window lists both shortcuts and names any macOS did not let FocusBar use.

Two inputs shaped this. The competitive scan was thin: five products verified, mostly from
store pages. It found that most timers fold stop into one start/stop toggle or offer start only.
None documents what a press does in a state where it does not apply, or what feedback a press
gives. Its list of shortcuts already taken by macOS, the launchers and the window managers
Engineers use (Control-Option and Option-Command are crowded) chose the defaults. The failure-mode
pass found ten ways this goes wrong. The ones that reshaped the draft:
- a mechanism that would need the very permission the plan rules out (hence AC-08);
- a stray or doubled press silently pausing or ending a focus while the menu bar is out of sight —
  hidden by a full-screen app or showing time only (hence the confirmation of AC-03 and the second
  press of AC-02);
- "finish" in a break meaning Stop and silently breaking the focus-intent chain (hence finish does
  nothing in a break, AC-04);
- a status that says "working" when macOS withholds presses (hence AC-07 and AC-08's protected
  typing);
- the notification permission prompt raised by a keystroke in another app (hence AC-13);
- a keyboard-only Engineer missing the popover-only notice that the history could not be opened
  this launch, so nothing recorded will be kept (hence AC-14).

**Traceability.** `focusbar_v1_plan.md` F15 ("System-wide shortcuts for start/pause-resume and
finish. Sensible defaults, no remap UI in v1"), R21 (above), §3.3 ("customizable/remappable hotkeys
(basic hotkeys *are* in — see F15)"), §9 forward note — for its constraint only, "no Accessibility
permission required" (see the last decision below), N1 ("never lose a session"), N5 (usable with
VoiceOver).

The owner's only input to this run is the instruction to proceed with this slice (2026-12-20).
Every decision below was taken by the author of this draft without asking, under the owner's
standing instruction of 2026-12-17 to take the recommended option. They are recorded here so that
none of them reads as an owner decision; any of them can be reopened:

- The defaults are **Control-Option-Command-P** (start/pause) and **Control-Option-Command-F**
  (finish). The scan found that family used by macOS only for accessibility keys (8, comma, period)
  and by a window manager only with the arrow keys; Control-Option and Option-Command are crowded.
- The shortcuts are on by default, as R21's "ship sensible defaults" reads; one switch turns both
  off (§8 keeps "off by default" open for the onboarding slice).
- Start/pause from idle starts a focus of the stored focus length with the task name typed in the
  popover's start form, if any, exactly as that form's start button for the stored length would.
- Finish acts on a second press within two seconds in the same segment; start/pause acts at once.
  What start/pause does is never lost: a pause is undone by the next press, and a start or start
  next is, at worst, followed by a pause that the confirmation shows (AC-03) and the next press
  resumes. A doubled press from idle therefore leaves a paused focus, and the confirmation of the
  second press says so.
- Finish does nothing during a break: the popover offers no control there that ends a break and
  keeps the cycle — its Stop returns to idle and drops the focus intent. Finish also does nothing
  while paused, since the popover offers no finishing control on a paused focus.
- Feedback is a confirmation on screen, not a sound: it says which of several reasons applied,
  stays silent in meetings, and is read by VoiceOver.
- The shortcuts are taken only once FocusBar has restored any session at launch.
- `focusbar_v1_plan.md` §9 is kept for its constraint — no Accessibility permission — and not for
  its wording "a monitored-events approach": watching other apps' key presses is what AC-08 rules
  out. How FocusBar receives its two combinations is `design`'s choice within AC-08.

## 2. Goals

- The Engineer can run a whole pomodoro day — start, pause, resume, move to the next segment,
  finish — without leaving the keyboard or the app they are working in.
- No press of a global shortcut that reaches FocusBar leaves the Engineer unsure what happened: it
  either does what the popover would have done and says so, or does nothing and says why. Where
  macOS keeps a press from FocusBar, the settings window explains when that happens (AC-07, AC-08).
- The shortcuts cost the Engineer nothing they did not choose: no permission, no keystroke of
  theirs seen by FocusBar, no combination kept from other apps once FocusBar is off or has quit.

## 3. Non-goals

- **No remapping.** The two combinations are fixed in v1 (`focusbar_v1_plan.md` §3.3). An
  Engineer whose combination clashes turns the shortcuts off; recording one's own is a later
  release.
- **No further actions.** No shortcut for Stop, convert to break, skip break or opening the popover.
  R21 names start/pause-resume and finish, and every added combination is another chance of a clash.
- **No undo of a finish.** A finished focus is recorded and cannot be resumed. The second press is
  the safeguard: the timer engine's frozen contract has no way back from a finish.
- **No per-shortcut switch.** Both shortcuts are on or both are off: one switch with one rule.
- **No sound on a press.** The confirmation is visual and spoken; FocusBar's notification sounds
  are unchanged.

## 4. User stories

### US-01: Drive the timer from the keyboard

**As an** Engineer
**I want** to start, pause, resume and move to the next segment with one key combination, from any
app
**So that** I never leave what I am working on to control the timer

### US-02: Finish a focus from the keyboard, safely

**As an** Engineer
**I want** to finish the current focus with a key combination, without a stray keystroke being able
to do it
**So that** the focus is recorded the moment I am done, and only when I mean it

### US-03: Know what a press did

**As an** Engineer, including one using VoiceOver or working in a full-screen app
**I want** every press of a shortcut to tell me what happened, or why nothing did
**So that** I never have to open the popover to check, and never leave a focus paused by mistake

### US-04: See and control the shortcuts

**As an** Engineer
**I want** to see which combinations FocusBar uses, whether each one is available, and to turn
them off
**So that** I can learn them and get my combinations back if they clash with another app

### US-05: Trust the shortcuts with my keyboard

**As an** Engineer
**I want** FocusBar to need no permission, see none of my other typing, and let go of its
combinations when it is off or has quit
**So that** adding a timer does not cost me privacy or other apps' shortcuts

## 5. Acceptance criteria

### AC-01 (US-01) — happy path

**Given** an Engineer with the global shortcuts on and FocusBar not the active app
**When** the Engineer presses the start/pause shortcut
**Then** FocusBar does what the popover's control for the current state does:
- from idle, it starts a focus of the stored focus length, with the task name typed in the
  popover's start form if there is one and otherwise with none, just as that form's start button
  for the stored length would;
- during a focus or a break, it pauses;
- while paused, it resumes;
- while resting between segments, it starts the next segment.

The menu-bar item and an open popover show the new state at once, and the active app stays the
active app.

### AC-02 (US-02) — happy path

**Given** an Engineer with the global shortcuts on and a focus running, or a focus in overtime
**When** the Engineer presses the finish shortcut once, then again within two seconds
**Then** the first press changes nothing and shows that a second press will finish the focus.
The second press ends the focus exactly as the popover would:
- a running focus ends early and is recorded as a partial focus;
- overtime ends and the focus is recorded with its overtime.

Today's figures and the post-session note prompt treat that focus exactly as one finished from the
popover. A single press, left alone, lapses after two seconds without changing anything.

### AC-03 (US-03) — happy path

**Given** an Engineer with the global shortcuts on, working in any app, including one in full
screen
**When** the Engineer presses either shortcut
**Then** a brief confirmation appears on the display the Engineer is working on. It says what the
press did — the new state and its time, for example "Paused · 12:34" — or what a second press will
do, or why nothing happened. It disappears on its own within two seconds and does not take the
Engineer's focus or accept clicks. Its text is announced to assistive technology. Every press
FocusBar receives gets one, whatever the menu-bar title format and whether or not the menu bar is
visible. Presses FocusBar never receives — a combination it could not take, protected typing, the
moments before the restore at launch — get none, and AC-07, AC-08 and AC-09 say when those are.

### AC-04 (US-01, US-02, US-03) — domain invariant

**Given** an Engineer with the global shortcuts on
**When** the Engineer presses a shortcut in a state where the popover offers no matching control —
start/pause during overtime; finish while idle, resting between segments, paused or on a break
**Then** the timer does not change, and the confirmation says in plain language why — overtime is
ended with Finish or Convert to Break; there is no focus to finish; a paused focus is resumed before
it is finished; a break is not finished, only paused or stopped from the menu bar. A global shortcut
never does anything the popover does not offer in that state.

### AC-05 (US-02, US-01) — domain invariant (concurrent)

**Given** an Engineer pressing the shortcuts in quick succession, or holding one down
**When** the presses arrive while the timer moves on by itself — a focus reaching its end, a break
ending, an automatic start — or a combination is held so that the keyboard repeats it
**Then** each held combination acts once, however long it is held. A second finish press finishes
only if it falls within two seconds of the first and in the same focus segment, without the timer
having been paused in between; otherwise the request has lapsed, and the press is handled afresh by
AC-02 or AC-04 in whatever state the timer is now — asking again in a focus or overtime, refusing
on a break, while resting or while paused. No pair of presses ever finishes a segment the Engineer
had not yet seen begin.

### AC-06 (US-04) — happy path

**Given** an Engineer with the settings window open
**When** the Engineer looks at the shortcut settings
**Then** the window lists each global shortcut with its action and its combination
(Control-Option-Command-P for start/pause, Control-Option-Command-F for finish), says that finish
needs a second press, and offers one switch, on by default, for both.

Turning it off stops both shortcuts within one second: their combinations then reach whichever
other app uses them. Turning it on takes them again. The choice is still in effect after FocusBar
is quit and opened again. The popover's controls that the shortcuts stand for name their
combination where the control is described.

### AC-07 (US-04) — error

**Given** an Engineer with the global shortcuts on
**When** macOS does not let FocusBar use one of the combinations — at launch, when the switch is
turned on, or later
**Then** the settings window names that shortcut as unavailable and says in plain language that
another app or macOS may already be using the combination. The other shortcut keeps working, and
the popover's controls still do everything. FocusBar tries again each time the switch is turned on
and each time FocusBar is opened. A shortcut is never shown as available when FocusBar does not
hold it.

### AC-08 (US-05) — authorization

**Given** an Engineer who has never granted FocusBar any permission beyond notifications
**When** the Engineer uses the global shortcuts, from installation onwards
**Then** they work without any permission request, any setting in System Settings or any prompt.
FocusBar never receives a key press other than its own two combinations, so nothing typed in
another app is visible to it.

While another app protects typing — a password field, a terminal's secure keyboard entry — macOS
delivers no shortcut to FocusBar. FocusBar makes no attempt to get round this, and the settings
window says that shortcuts do not work during protected typing.

### AC-09 (US-05) — happy path

**Given** an Engineer with the global shortcuts on
**When** FocusBar quits, or is opening and has not yet restored the session that was running
**Then**:
- After quitting, FocusBar holds neither combination, and both reach whichever other app uses them.
- While opening, FocusBar takes its combinations only once any running session has been restored.
  A press before that does nothing in FocusBar, so it cannot race the restore.

### AC-10 (US-01) — cross-context

**Given** an Engineer who confirmed a reset of local data that is still in progress
**When** the Engineer presses the start/pause shortcut from idle or while resting between segments
**Then** nothing starts, as for every other way to start during a reset (`app-chrome-settings`
AC-12), and the confirmation says that starting waits for the reset to finish. A finish press
during a reset finds no focus to finish (AC-04): a reset runs only while no session is in progress
(`app-chrome-settings` AC-11).

### AC-11 (US-04) — cross-context

**Given** an Engineer who turned the global shortcuts off
**When** the Engineer resets local data
**Then** the global shortcuts setting is among the settings the reset returns to their first-launch
values: the shortcuts are on again and FocusBar takes their combinations again, without a relaunch.
An open settings window shows the switch on.

### AC-12 (US-04) — cross-context

**Given** a launch in which FocusBar could not open its stored data
**When** the Engineer turns the global shortcuts on or off
**Then** the change takes effect for this launch, and, like every other setting that launch, it is
not remembered for the next one (`settings-presets` AC-11).

### AC-13 (US-01) — cross-context

**Given** an Engineer who has never been asked for notification permission
**When** a press of the start/pause shortcut leaves a focus running — a start from idle, a start of
the next segment into a focus, or a resume of a paused focus
**Then** the focus runs and no permission request appears over the app the Engineer is typing in.
The request is made the next time a focus begins running through the popover instead, and until
then FocusBar behaves as it does with permission not yet decided.

### AC-14 (US-03) — cross-context

**Given** a launch in which FocusBar could not open its stored data, so nothing this launch records
will be kept
**When** the Engineer starts a focus with the start/pause shortcut
**Then** the confirmation also carries the notice the popover shows for that launch — that the
history could not be opened and has not been discarded. A keyboard-only Engineer learns it without
opening the popover.

### AC-15 (US-01, US-04) — cross-context

**Given** an Engineer who types in a keyboard layout other than US English, or switches input
source while FocusBar runs, including to one without Latin letters
**When** the Engineer presses the shortcut keys
**Then** the shortcuts keep working after every input-source switch, and the settings window names
each combination with the key the way the Engineer's keyboard layout labels it.

## 6. Non-functional requirements

| Aspect | Target | Measurement |
|---|---|---|
| Press handled to new state shown (AC-01, AC-02) | ≤ 100 ms p95 from FocusBar receiving the press to the menu-bar title and the confirmation reflecting the new state | in-suite benchmark driving the shortcut handler, one warm-up then p95 over at least 20 iterations, on the CI runner |
| Confirmation lifetime and focus (AC-03) | shown ≤ 2 s; 0 changes of the active app or key window caused by it | test reading the confirmation's dismissal time from an injected clock and its focus behaviour |
| Switch applied (AC-06) | both combinations released or taken ≤ 1 s from the switch, 0 combinations held after off | test with a substitute for the system's shortcut service, counting held combinations |
| Released at quit (AC-09) | 0 combinations held after the quit sequence | same substitute, after the app's quit path runs |
| Key presses observed (AC-08) | 0 key presses other than the two combinations reach FocusBar; 0 permission prompts | structural check that FocusBar uses no facility that observes other apps' key presses, plus manual check in the running app; manual part reported as unmeasured until run |
| Status honesty (AC-07) | 0 cases of a shortcut shown available while not held, over every outcome the system's shortcut service can report | test with the substitute failing each combination in turn |
| Work added to launch | ≤ 20 ms on the main thread to take both combinations | in-suite measurement on the CI runner |
| Accidental finish (AC-02, AC-05) | 0 finishes from a single press, from a held combination, or from two presses in different segments | unit test over the press sequence × timer state matrix |

> The latency rows follow `today-worklog`'s convention: measured inside the suite the gate runs, on
> the CI runner. A figure taken on a developer machine is reported as such and does not close the
> row. What only the running app can show — that a press really arrives from another app, over a
> full-screen app, and under protected typing — is checked by hand and reported as unmeasured until
> it is.

## 6.1 Security / privacy

- **Data classification:** Confidential, unchanged: focus intents and notes may name projects or
  clients. This feature adds one non-sensitive preference (the global shortcuts switch).
- **Personal data touched:** None new. The confirmation shows the timer's state and time, never the
  task name, so a screen share does not reveal it.
- **AuthZ/AuthN impact:** None new. FocusBar requests no permission for this feature. It still runs
  under App Sandbox and never observes other apps' key presses (AC-08).
- **Abuse cases:**
  - Keystroke capture: FocusBar receives only its own two combinations, so typing in other apps,
    passwords included, never reaches it (AC-08).
  - A stray keystroke ending a focus: finish needs a second press in the same segment (AC-02,
    AC-05).
  - Combinations kept from other apps: released when the switch is off and at quit (AC-06, AC-09).
  - A status that misleads: unavailable shortcuts are named, and protected typing is explained
    (AC-07, AC-08).
  - Someone else at the unlocked Mac pressing the shortcuts: not defended. The Mac's login is the
    boundary, as for the popover.
- **Security review:** N/A. There is no new authorization boundary, no network and no new personal
  data. The one privacy-relevant property, never observing other key presses, is AC-08 and its
  NFR row.

## 7. Metrics / KPIs

All four are measured from a dogfood log over 14 consecutive days of daily use after the feature is
merged, the same plan as `today-worklog` §7 and `app-chrome-settings` §7. Those windows have not
been run, so this one is a carried debt from the start and is reported as "not run" until it is.

- **Keyboard adoption** — baseline: 0% (no shortcuts); target: at least 50% of the focuses in the
  window started or finished by shortcut.
- **Unsure presses** — baseline: not logged; target: 0 log entries of "I pressed it and did not know
  what happened".
- **Accidental changes** — baseline: not logged; target: 0 log entries of a focus paused or finished
  by a press the Engineer did not mean.
- **Clashes** — baseline: not logged; target: 0 log entries of another app's shortcut lost to
  FocusBar, and the shortcuts still on at the end of the window.

## 8. Open questions

- [ ] Should the shortcuts be off by default, offered by first-run onboarding instead? Default now:
  on, as R21's "sensible defaults" reads. Revisit with the "Clashes" KPI. — owner: Andrii R (default
  taken by the author under the standing instruction), due: `specify` of `first-run-onboarding`
- [ ] Can FocusBar tell, before claiming, that another app already uses a combination? Default now:
  only what macOS refuses is reported as unavailable (AC-07). — owner: Andrii R (default taken by
  the author under the standing instruction), due: `design` of this feature
- [ ] Should a shortcut for opening the popover, or for skipping a break, follow? Default now: no
  (§3). — owner: Andrii R (default taken by the author under the standing instruction), due:
  `specify` of Month 7 (`v1.1.0`)
