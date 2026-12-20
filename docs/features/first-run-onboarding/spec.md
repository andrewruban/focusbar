---
status: Draft
owner: "Andrii R"
reviewers: ["Tech Lead", "Security Lead"]
updated_at: "2026-12-20"
feature_size: "M"
---

# Spec — first-run-onboarding

> **Glossary:** [CONTEXT](./CONTEXT.md) — feature-scoped. The Engineer and the engine terms are
> canonical in `docs/features/timer-core/CONTEXT.md`; preset, rhythm settings, behaviour toggles,
> next-segment application and the settings window in `docs/features/settings-presets/CONTEXT.md`;
> local data, reset local data, open at login, approval needed, Dock icon and "stored data not
> reachable this launch" in `docs/features/app-chrome-settings/CONTEXT.md`; global shortcut,
> global shortcuts setting and unavailable shortcut in `docs/features/global-hotkeys/CONTEXT.md`.
> **Reference module / docs / channels used:** `focusbar_v1_plan.md` §3.1 (F16), §3.2 (S1, the
> floating widget, deferred), §5 (R22), §6 (N5), §9 (App Store readiness) · `ROADMAP.md` Month 6 ·
> `docs/features/app-chrome-settings/spec.md` (§3's note on hiding the menu-bar item, AC-02–AC-04,
> AC-06b, AC-09, AC-16, AC-17, §8's two questions addressed to this slice) ·
> `docs/features/global-hotkeys/spec.md` (§8's first question, AC-06, AC-07, AC-13) ·
> `docs/features/session-flow/spec.md` (AC-10, the notification permission) ·
> `App/FocusBar/FocusBarApp.swift` (the launch sequence) · `App/FocusBar/Settings/Presets.swift`
> (the three presets and their numbers) · `App/FocusBar/AppChrome/AppChromePreferences.swift` (the
> preferences a reset clears) · `App/FocusBar/Notifications/NotificationManager.swift`
> (`requestPermissionIfNeeded`).

## 1. Context

**What we're solving.** FocusBar is a menu-bar-only app: by default it has no Dock icon and opens no
window. An Engineer who installs it and opens it from Finder or Launchpad sees nothing happen except
a small item appearing in the menu bar — which on a MacBook with a crowded menu bar macOS may hide
behind the camera notch without saying so. They get the Deep Work rhythm (50-minute focus) without
learning that Classic and Sprint exist, are asked for notification permission by a system prompt
the first time they start a focus, at a moment that has nothing to do with notifications, and find
FocusBar gone after the next restart because open at login is off. Every one of those choices
already exists in the settings window; a first-time Engineer just has no reason to open it.

**Why now.** First-run onboarding is F16/R22 of `focusbar_v1_plan.md` — "On first launch, one short
onboarding screen lets the user pick a default preset (Classic / Deep Work / Sprint) and toggle:
show in menu bar, notifications, floating widget, launch at login. Skippable in one action; never
shown again after completion." — and Month 6 of `ROADMAP.md` is the `v1.0.0` launch. This is the
third of Month 6's four slices: `app-chrome-settings` shipped as `v0.6.0`, and `global-hotkeys` is
shipped on its branch for review. Two of their open questions were left to this slice.

**The committed approach.** One welcome window, opened by FocusBar on a first launch only. It says
where FocusBar lives and how to reach it if the menu bar hides it, and offers four choices — a
preset, the Dock icon, open at login, the global shortcuts — plus a button that asks macOS for
notification permission there and then. Start applies what the Engineer changed in it; Skip,
Escape or closing the window applies nothing. Either way it never comes back, unless the Engineer
resets local data. An Engineer who has used FocusBar before never sees it.

Two inputs shaped this. The competitive scan found no menu-bar utility or focus timer that combines
a short, skippable first-run choice with pointing at where the menu-bar item lives, notch included;
they leave the permission prompt to an arbitrary moment and the login choice to a settings pane.
It also brought Apple's guidance: onboarding fast and optional, a skipped flow not shown again,
permission asked when the Engineer reaches for the function, and — App Review 2.4.5(iii) — no
launch at login without consent. The failure-mode pass found ten ways this goes wrong. The ones
that reshaped the draft:
- R22's "show in menu bar" toggle, turned off with the Dock icon off, leaves FocusBar running with
  nothing on screen and no way back a first-time Engineer would know (hence no such toggle, §3);
- open at login switched on by default or by Skip, or shown as on while macOS still needs approval
  (hence AC-05);
- an Engineer upgrading from an earlier version taken for a new one, and their custom rhythm
  overwritten by the welcome's preset (hence AC-06 and AC-13);
- a launch whose stored data cannot be opened showing the welcome every time, or dropping its
  choices at quit (hence AC-06);
- a notifications switch that disagrees with what macOS allows (hence AC-04's button, not a switch);
- a window opened by a menu-bar-only app getting lost behind other apps (hence AC-08).

**Traceability.** `focusbar_v1_plan.md` F16 ("One short screen: pick default preset + toggle menu
bar / notifications / floating widget / launch-at-login. Skippable."), R22 (above), S1 (the floating
widget is a stretch, deferred to `v1.1.0`), N5 ("menu bar and popover usable via keyboard and
VoiceOver"), §9 (sandbox-friendly launch at login; "Every button works; no placeholder text");
`app-chrome-settings` §3 ("Hiding it is the first-run onboarding slice's 'show
in menu bar' toggle (R22), which must also answer how the Engineer then reaches the app") and §8;
`global-hotkeys` §8 ("Should the shortcuts be off by default, offered by first-run onboarding
instead?").

The owner's only input to this run is the instruction to keep going until the app is ready
(2026-12-20). Every decision below was taken by the author of this draft without asking, under the
owner's standing instruction of 2026-12-17 to take the recommended option. They are recorded here
so that none of them reads as an owner decision; any of them can be reopened:

- **No "show in menu bar" toggle.** The menu-bar item stays always shown, as in
  `app-chrome-settings`. R22's toggle is answered by the Dock icon instead: the welcome offers it as
  the way to keep FocusBar in view when the menu bar hides the item. Hiding the item would need an
  answer to "how does the Engineer get back in" that a first-time Engineer would not know.
- **No floating-widget toggle.** The widget is S1, deferred to `v1.1.0`; a switch for a feature
  that does not exist would be placeholder functionality (§9).
- **Notifications are a button, not a switch.** FocusBar has no notifications setting of its own —
  macOS's permission decides (session-flow AC-10). A switch that only held back the prompt would
  show "off" while macOS might allow notifications, and "on" while macOS might not. The button asks
  macOS when the Engineer presses it, and the row then shows macOS's answer. Not pressing it leaves
  today's behaviour: macOS is asked at the first focus started by a route other than a global
  shortcut (session-flow AC-10, `global-hotkeys` AC-13).
- **Open at login is off until the Engineer turns it on**, and it is the same setting the settings
  window shows (closing `app-chrome-settings` §8's second question).
- **The global shortcuts stay on by default** and the welcome shows both combinations with the
  switch that turns them off (closing `global-hotkeys` §8's first question).
- **Choices are applied on Start, and only the ones the Engineer changed** — a choice is changed when
  its value at Start differs from the value the welcome showed when it opened. Skip applies nothing.
  The welcome shows what is in effect when it opens and does not follow a change made in the
  settings window while it is open; such a change is kept unless the Engineer changed the same
  choice in the welcome (AC-12).
- **The welcome is the one window FocusBar opens on its own, and only on a first launch.** This
  narrows `app-chrome-settings` AC-06b ("no window opens and FocusBar does not take the Engineer's
  focus") to launches that are not a first launch; that spec carries a pointer to this one. A first
  launch is always the Engineer opening FocusBar, with one rare exception: after a reset in which
  macOS did not accept turning open at login off (`app-chrome-settings` AC-16), quitting with the
  welcome still open makes the next login a first launch, and the welcome opens then too. FocusBar
  cannot tell a start at login from the Engineer opening it, and a first launch is where the
  welcome belongs.
- **A reset brings the welcome back at once**, as the first-launch state `app-chrome-settings`
  AC-09 returns to (closing its §8 first question), without waiting for the next launch — as soon as
  the Engineer has dismissed the reset's outcome message, so the two never compete for the front
  (tightened at `design`, 2026-12-20).
- **When a choice made in the welcome does not fully take effect** — open at login waiting for
  approval or refused, or the rhythm not saved — FocusBar opens the settings window, which already
  shows what is in effect and how to fix it, carrying the message for what went wrong, instead of
  adding a second way to report it.
- Every tightening made in `clarify` (2026-12-20) — ten findings — was resolved the same way. The
  ones that change what the Engineer sees: a focus started from the popover while the welcome is
  open still asks for notification permission (AC-04); approval needed counts as on and macOS is
  never asked to undo a change made in System Settings meanwhile (AC-05); a successful Start opens
  no other window (AC-02); every route back to FocusBar brings the welcome forward while it is open
  (AC-08); the next-segment line follows the timer (AC-09); unsaved settings-window rhythm edits
  give way to a preset changed in the welcome (AC-12); any value saved before counts as local data,
  even a default one (AC-06).
- **No "show the welcome again" entry.** Apple's guidance asks for a skipped flow to stay findable;
  every choice in the welcome is in the settings window, which is that place.

## 2. Goals

- A first-time Engineer leaves the welcome knowing where FocusBar lives and how to reach it, with
  the rhythm, Dock icon, open at login and global shortcuts they chose, and without having had to
  find the settings window.
- Nothing is turned on, asked or changed that the Engineer did not choose: skipping changes nothing,
  macOS is asked for permission only when the Engineer presses the button, and every row shows what
  macOS actually allows.
- No Engineer who has already used FocusBar, and no launch that cannot tell whether they have, ever
  sees the welcome; an Engineer who finished or skipped it sees it again only after resetting local
  data.

## 3. Non-goals

- **No hiding the menu-bar item.** See §1. It stays out of `v1.0.0`.
- **No floating-widget toggle.** The widget is deferred to `v1.1.0` (S1).
- **No menu-bar title format, behaviour toggles, sound or worklog choices.** They have sensible
  defaults and live in the settings window; each one added makes the screen longer than "one short
  screen".
- **No tour, no second page and no sample session.** One window with one page.
- **No "show the welcome again".** See §1.
- **No check of where the app was opened from.** Open at login is offered wherever FocusBar runs; a
  copy run from a disk image or the Downloads folder is left to release packaging (§8).

## 4. User stories

### US-01: Set FocusBar up in one step

**As an** Engineer opening FocusBar for the first time, including one using only the keyboard or
VoiceOver
**I want** one short window to choose my rhythm and how FocusBar shows itself and starts
**So that** it works my way from my first focus without my having to find the settings window

### US-02: Skip it and start

**As an** Engineer who wants to start at once
**I want** to dismiss the welcome in one action, keeping every default
**So that** setting up never stands between me and a focus

### US-03: Know where FocusBar lives

**As an** Engineer new to a menu-bar-only app
**I want** to be told where FocusBar is and what to do if I cannot see it
**So that** I never lose the app behind the notch or after closing a window

### US-04: Decide permissions and startup myself

**As an** Engineer
**I want** FocusBar to ask macOS for notifications and to open at login only when I say so, and to
show me what macOS actually allows
**So that** nothing is turned on behind my back and nothing claims to be on when it is not

### US-05: Never see it again unless I start over

**As an** Engineer who has already set FocusBar up or used it
**I want** the welcome never to appear again, and never to change what I already chose, unless I
reset local data
**So that** it never nags me or undoes my settings

## 5. Acceptance criteria

### AC-01 (US-01, US-03) — happy path

**Given** an Engineer on a first launch
**When** FocusBar has finished restoring at launch
**Then** the welcome opens in front of other apps and has the keyboard focus, so the keyboard and
VoiceOver land in it. It shows:
- where FocusBar lives — the menu bar at the top of the screen — and what to do if the item cannot
  be seen: turn on the Dock icon, use the global shortcuts, or open FocusBar again from Finder,
  Launchpad or Spotlight, which brings its window to the front (AC-08);
- the three presets — Classic, Deep Work and Sprint — each with its focus and break lengths, with
  the one the rhythm settings match selected (Deep Work on a first launch);
- the Dock icon switch, off;
- the open-at-login switch, showing the state macOS reports when the welcome opens: off on a clean
  install; after a reset it may be on, or waiting for approval, which the row names as such
  (`app-chrome-settings` AC-03) and which counts as on, since the Engineer has asked for it;
- the global shortcuts switch, on, with both combinations named as the settings window names them;
- the notifications row (AC-04);
- Start, the default action (Return), and Skip (Escape).

Every control can be reached and used from the keyboard, and each is announced to VoiceOver by
what it does and its current value.

### AC-02 (US-01) — happy path

**Given** an Engineer in the welcome who changes any of its choices
**When** the Engineer chooses Start
**Then** FocusBar applies each choice the Engineer changed — whose value at Start differs from the
one the welcome showed when it opened — and only those:
- a preset sets the rhythm settings to that preset's four numbers, leaving the behaviour toggles as
  they are, and applies under next-segment application like a preset chosen in the settings window;
- the Dock icon appears or disappears at once;
- the global shortcuts are taken or released;
- open at login is turned on or off with macOS (AC-05).

The welcome closes and is recorded as finished. When every choice takes effect nothing else opens;
a settings window opened afterwards shows the values now in effect.

### AC-03 (US-02) — happy path

**Given** an Engineer in the welcome, whatever they have changed in it
**When** the Engineer chooses Skip, presses Escape or closes the window
**Then** the welcome closes and is recorded as finished, and nothing else changes: the rhythm, the
Dock icon, open at login and the global shortcuts are exactly as they were when it opened, and macOS
is not asked for anything

### AC-04 (US-04) — authorization

**Given** an Engineer in the welcome whose notification permission macOS has not yet been asked
for
**When** the Engineer chooses the notifications row's button to allow notifications
**Then** macOS's own permission request appears at once, and once the Engineer answers it the row
shows macOS's answer: that notifications are on, or that they are off and where in System Settings
to turn them on. FocusBar never asks again by itself (session-flow AC-10). If the Engineer does not
choose the button, the welcome itself asks macOS nothing, and the first focus started by a route
other than a global shortcut asks, as it does today (session-flow AC-10, `global-hotkeys` AC-13) —
including a focus started from the popover while the welcome is still open. If macOS already has an answer when the welcome opens — after a reset, for
example — the row shows that answer and offers no button

### AC-05 (US-04) — authorization

**Given** an Engineer in the welcome
**When** the Engineer changes the open-at-login switch and chooses Start
**Then** FocusBar asks macOS to turn open at login on or off, as the settings window does — only if
the switch at Start differs both from the state the welcome showed when it opened and from the
state macOS reports at Start, so a change the Engineer made meanwhile in System Settings is never
undone. The welcome does not re-read macOS's state while it is open. If macOS does what was asked,
nothing more is shown. If macOS needs the Engineer's approval first, or does
not accept the change, FocusBar does not present the choice as made: it opens the settings window,
whose open-at-login setting shows the state macOS reports and, as after a change made in that
window, says in plain language that macOS did not accept the change, or, for approval needed, where
in System Settings to allow it (`app-chrome-settings` AC-02, AC-03). Open at login is never turned on
by Skip, by Start with the switch left as it was, or by any launch

### AC-06 (US-05) — domain invariant

**Given** any launch of FocusBar
**When** FocusBar has finished starting
**Then** the welcome opens only if this is a first launch. It does not open, and no window opens
(`app-chrome-settings` AC-06b):
- once the welcome has been recorded as finished;
- when FocusBar holds any local data — a recorded session, a note, a recent task name, a session to
  restore, or any setting or preference saved before, by this version or an earlier one, even one
  saved back to its default value; closing the settings window saves the rhythm shown in it, so it
  counts too. The bookkeeping FocusBar writes on its own — the note prompt's starting point while
  starting, the idle timer state it keeps at every quit — is not counted; anything the Engineer
  records or changes is;
- in a launch whose stored data — the history and rhythm settings that can fail to open — is not
  reachable. The welcome is neither shown nor recorded as finished in that launch. Preferences kept
  outside the stored data (the Dock icon, the menu-bar title format, the global shortcuts setting)
  are still saved in such a launch, as `app-chrome-settings` keeps them, and count at the next
  launch like any other local data.

If FocusBar quits while the welcome is open, it is not recorded as finished. It opens again at the
next launch only if that launch is still a first launch — that is, if the Engineer recorded or
changed nothing while it was open. Open at login is held by macOS, not local data, so it decides nothing
here: an Engineer whose only trace is open at login on is on a first launch

### AC-07 (US-01) — error

**Given** an Engineer in the welcome who has chosen a preset other than the one in effect
**When** the Engineer chooses Start and FocusBar cannot save the rhythm settings
**Then** the chosen preset is in effect for this launch but not saved, as for a rhythm the settings
window could not save (`settings-presets` AC-10, AC-11); the Engineer's other choices are still
applied; the welcome closes and is recorded as finished — the record does not depend on the stored
data, so it is kept even though the rhythm is not; and FocusBar opens the settings window, which
says in plain language that the rhythm could not be saved. When open at login also did not take
effect (AC-05), the one settings window carries both messages, each where that setting is shown

### AC-08 (US-03) — cross-context

**Given** an Engineer with the welcome open who has switched to another app, so the welcome is
behind it
**When** the Engineer comes back to FocusBar by any route that would bring the settings window
forward — opening FocusBar again from Finder, Launchpad or Spotlight, or, with the Dock icon shown,
clicking it or choosing FocusBar in the app switcher
**Then** the welcome comes to the front, in place of the settings window that `app-chrome-settings`
AC-06 and AC-17 bring forward — also when the settings window is open too — and keeps the choices
made in it so far. Clicking the menu-bar item opens the popover as usual, and the settings command
(⌘,) opens the settings window as usual, while the welcome is open

### AC-09 (US-01) — cross-context

**Given** an Engineer with a session in progress while the welcome is open — started from the
popover or with a global shortcut
**When** the Engineer looks at the presets in the welcome and then chooses Start with a different
preset
**Then** while a session is in progress — a focus, overtime, a break or a paused segment, not resting
between segments or idle — the welcome says, next to the presets, that a new preset applies from the
next segment; the line appears and disappears as the timer changes while the welcome is open. After
Start the running segment keeps its length while the next one uses the chosen preset, as
next-segment application says

### AC-10 (US-05) — cross-context

**Given** an Engineer who has finished or skipped the welcome
**When** the Engineer resets local data and the reset succeeds
**Then** the welcome opens as soon as the Engineer has dismissed the message that the reset is done —
without waiting for the next launch — as on a first launch, in front of the settings window, showing
the defaults that are now in effect and open at login as macOS reports it, which may still be on
when macOS did not accept turning it off (`app-chrome-settings` AC-16). When a reset fails or is
refused, the welcome does not open

### AC-11 (US-01, US-04) — cross-context

**Given** an Engineer in the welcome
**When** the welcome shows the global shortcuts and macOS has not let FocusBar use one of them
**Then** the welcome names that combination as unavailable, as the settings window does
(`global-hotkeys` AC-07). The switch is the same global shortcuts setting: turning it off and
choosing Start releases both combinations, and the settings window then shows it off

### AC-12 (US-05) — domain invariant

**Given** an Engineer in the welcome who meanwhile changes a setting in the settings window — the
rhythm, the Dock icon, open at login or the global shortcuts
**When** the Engineer chooses Start
**Then** the setting changed in the settings window keeps that value, unless the Engineer also
changed the same choice in the welcome, in which case the welcome's choice applies. Start never
writes back a value the Engineer did not change in the welcome, and the welcome does not follow the
change made in the settings window while it is open. A rhythm edited but not yet saved in an open
settings window (it saves when that window closes) counts as changed there: when the Engineer also
changed the preset in the welcome, Start replaces those unsaved edits with the preset's numbers in
the window too, so the window's later save keeps the preset; otherwise Start leaves them for the
window to save

### AC-13 (US-05) — domain invariant

**Given** an Engineer upgrading from an earlier version of FocusBar who has any local data — a
custom rhythm, the Dock icon on, or a recorded session, for example — and no record of the welcome
**When** FocusBar starts for the first time after the upgrade
**Then** the welcome does not open, and the rhythm, the Dock icon and open at login are exactly as
they were before the upgrade

## 6. Non-functional requirements

| Aspect | Target | Measurement |
|---|---|---|
| Welcome shown (AC-01) | ≤ 1 s from the launch restore returning to the welcome window being key | in-suite test of the launch wiring with an injected clock, on the CI runner |
| Start applied (AC-02) | every changed choice in effect ≤ 1 s from Start; 0 writes of a choice whose value at Start equals the one shown when the welcome opened | test with substitutes for the preference store, the login service and the settings store, counting writes |
| Skip applies nothing (AC-03) | 0 settings, preference or login writes and 0 permission requests after Skip, Escape or closing the window | same substitutes, over the three ways of ending |
| Permission asked only on request (AC-04) | 0 permission requests made by the welcome unless the button is chosen; exactly 1 when it is | test with a substitute for the notification centre |
| Shown only on a first launch (AC-06, AC-13) | the welcome shown exactly when it is a first launch, over every combination of: welcome recorded or not, each kind of local data present or absent, stored data reachable or not, and open at login off, on or waiting for approval (which decides nothing) | unit test over the launch-state matrix |
| Work added to a launch that is not a first launch | ≤ 20 ms p95 from the launch restore returning to the decision not to show the welcome, on an on-disk store holding data; the store read runs off the main thread | in-suite benchmark on the CI runner, one warm-up then p95 over at least 20 iterations |
| Fits the smallest supported display | the whole welcome visible without scrolling in 1280 × 800 points, less the menu bar | test of the window's fitting size |
| Keyboard and VoiceOver (AC-01) | every control reachable by Tab and announced with a label and value; Return starts, Escape skips | test over the view's controls and key handling, plus a manual VoiceOver pass reported as unmeasured until run |

> The latency rows follow `today-worklog`'s convention: measured inside the suite the gate runs, on
> the CI runner; a figure taken on a developer machine is reported as such and does not close the
> row. What only the running app can show — the welcome taking focus over other apps on a real
> first launch, macOS's own permission and login prompts, VoiceOver's reading — is checked by hand
> and reported as unmeasured until it is.

## 6.1 Security / privacy

- **Data classification:** Confidential, unchanged: focus intents and notes may name projects or
  clients. This feature adds one non-sensitive record (welcome finished) and shows no stored text.
- **Personal data touched:** None new.
- **AuthZ/AuthN impact:** None new. The only macOS permission involved is notifications, already
  requested today; this feature lets the Engineer ask for it earlier, on purpose. Open at login is
  the existing setting, behind the Engineer's explicit choice. FocusBar still runs under App
  Sandbox and makes no network call.
- **Abuse cases:**
  - Launch at login without consent: off by default, turned on only by the switch and Start, never
    by Skip or a launch (AC-05); App Review 2.4.5(iii).
  - A permission prompt the Engineer did not ask for: only the button raises it (AC-04).
  - Settings silently overwritten: the welcome never opens for an Engineer with local data, and
    Start writes only what was changed in it (AC-06, AC-12, AC-13).
  - An app with no way back in: the menu-bar item is never hidden, and the welcome names three ways
    to reach FocusBar (AC-01, §3).
  - Someone else at the unlocked Mac: not defended; the Mac's login is the boundary, as elsewhere.
- **Security review:** N/A. No new authorization boundary, no network, no new personal data; the
  two consent properties are AC-04 and AC-05 with their NFR rows.

## 7. Metrics / KPIs

FocusBar records no analytics and makes no network call, so these are measured by hand: three runs
of a clean macOS user account (the `v1.0.0` launch checklist's "installs cleanly on a clean macOS
user account") and the 14-day dogfood log `today-worklog` §7 set up. Neither has been run, so all
four are carried debts from the start, reported as "not run" until they are.

- **Time to get past the welcome** — baseline: none (no welcome); target: median ≤ 30 s from
  opening FocusBar to the welcome closed, over the three clean-account runs, Start or Skip.
- **First focus soon after installing** — baseline: not measured; target: a focus started within
  2 minutes of the first launch in 3 of 3 clean-account runs.
- **Lost app** — baseline: not logged; target: 0 clean-account runs or log entries of "I could not
  find FocusBar after closing the welcome".
- **Welcome where it should not be** — baseline: none; target: 0 showings on the dogfood Mac after
  upgrading from `v0.6.0`, and 0 settings changed by the upgrade.

## 8. Open questions

- [ ] Should open at login be offered only when FocusBar runs from an Applications folder, since a
  copy run from a disk image or the Downloads folder may not be there at the next login? Default
  now: offered everywhere; the release's disk image asks the Engineer to drag FocusBar to
  Applications. — owner: Andrii R (default taken by the author under the standing instruction),
  due: `specify` of release packaging
- [ ] Should the welcome be reachable again from the settings window or the menu? Default now: no —
  every choice in it is in the settings window (§3). Revisit with the "Lost app" KPI. — owner:
  Andrii R (default taken by the author under the standing instruction), due: `specify` of Month 7
  (`v1.1.0`)
- [ ] Should the welcome offer the menu-bar title format, for an Engineer whose menu bar is
  crowded? Default now: no (§3); the Dock icon is the welcome's answer to a hidden item. — owner:
  Andrii R (default taken by the author under the standing instruction), due: `specify` of Month 7
  (`v1.1.0`)
