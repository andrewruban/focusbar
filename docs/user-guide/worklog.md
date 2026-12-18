# Today & the worklog

The popover has two sides, **Timer** and **Today**, with a switch between them. Today shows what you
have completed since midnight and lets you copy it as Markdown — into a stand-up note, a pull
request, a journal.

The popover always opens on the Timer side. Switching to Today never touches a running session: the
timer keeps counting, and the menu-bar title does not change.

## What Today shows

Four figures for the current calendar day, in your Mac's time zone:

- **Focus time** — the total of your completed focus sessions.
- **Sessions** — every completed focus recorded today, including one you ended early.
- **Pomodoros** — the sessions that ran their full planned length.
- **Overtime** — the time you kept working past zero, and whether it is counted in focus time.

Below them, one line per session, in the order they were recorded: the time it was recorded, how
long it ran, any overtime, the task name you gave it (or *Untitled*), and its note if you left one.
A long line is shortened to fit; the copied text always carries it in full.

A session is recorded the moment it finishes, and belongs to the day it was **recorded** in. One
that starts before midnight and finishes after it appears on the new day (see also *Known limits*
below for a session that finishes while the Mac is asleep). Breaks are not listed and are not
counted.

Durations are shown in whole minutes, rounded to the nearest minute (30 seconds rounds up), so a
session of under 30 seconds reads as `0m`. Each total is the sum of the minutes shown on the lines,
so the worklog always adds up; in exchange a total can differ from the exact recorded time by up to
half a minute per session. Whether a session counts as a pomodoro is decided on the exact time, not
the rounded one: 24 m 40 s of a planned 25 is shown as `25m` and is still not a pomodoro.

The view follows what you do while it is open: finishing a focus, saving a note, or changing the
overtime setting updates it without reopening the popover. At midnight it moves to the new day.

## Copy as Markdown

**Copy as Markdown** puts the day on the clipboard as plain text:

```markdown
## Worklog — 2026-12-17

- Focus time: 2h 02m
- Sessions: 5 · Pomodoros: 3
- Overtime: 10m (included in focus time)

- 10:25 · 25m — Review PR 482 — merged after two fixes
- 11:10 · 25m +10m overtime — Draft the migration plan
- 14:02 · 12m — Untitled
- 15:30 · 50m — Deep work block
- 16:00 · 0m — Quick check
```

The format is the same whatever your Mac's language and region settings: the date is
`year-month-day`, times are 24-hour. Characters in a task name or note that Markdown would treat as
formatting are escaped with a backslash, so the text reads as you typed it wherever Markdown is
rendered. A plain web address you typed is not altered; it is written between angle brackets
(`<https://example.com/a_b>`), which is how Markdown marks a link whose text is its address.

The button reads the day again at the moment you press it, so the text is never older than the
click. It briefly shows **Copied** when the clipboard took the text. On a day with no sessions, or
when the day could not be read, there is nothing to copy and the button is unavailable.

Copying is the only way this data leaves the app. FocusBar writes no file and makes no network
connection for the worklog, and nothing reaches the clipboard until you press the button.

## Counting overtime as focus time

**Settings → Worklog → Count overtime as focus time** is on by default: a 25-minute focus that ran
10 minutes over adds 35 minutes to focus time. Turn it off and it adds 25; the Overtime figure still
shows the 10 minutes, marked *not included in focus time*.

The toggle is greyed out until FocusBar has read the stored setting; if it cannot be read, it stays
greyed out and is read again the next time you open Settings.

The setting changes how the totals are **added up**, not what is stored. Turning it back on restores
the earlier total exactly, for today's sessions and for every earlier one.

## When the figures may be incomplete

Today says **"Today's figures may be incomplete."** — and the copied text carries the same line —
when FocusBar knows the day's record may be missing something:

- a session recorded today could not be read back;
- the session store could not be opened at launch, so this launch's sessions are not being saved;
- a focus finished during this launch but its record failed to save.

In the last case the statement lasts until the day ends or you quit FocusBar; after a relaunch the
day reads as complete although that session is missing.

If the day — or the overtime setting it is added up under — cannot be read at all, Today says **"Today's sessions couldn't be loaded."** and shows no
figures — zeros there would look like an empty day.

## Known limits

- **Overtime across sleep.** Overtime is measured by the clock. If your Mac sleeps while a focus is
  in overtime, the time asleep counts as overtime when it wakes, and that is what Today reports.
- **A session that finishes while the Mac sleeps or FocusBar is closed** is recorded when the Mac
  wakes or the app is next opened, and is listed at that time, on that day. A focus that ran out at
  23:50 while the lid was shut appears on the next day if you open it after midnight.
- **The clipboard is shared.** Once copied, the text is on the system clipboard like anything else
  you copy: clipboard-history tools can keep it, and Universal Clipboard can carry it to your other
  devices. FocusBar does not mark it as private.
