---
status: Living
updated_at: "2026-12-17"
---

# Domain Context — today-worklog

Feature-scoped terms. The Engineer role and the engine terms (segment, overtime, `FocusSession`)
are canonical in `docs/features/timer-core/CONTEXT.md`; completed-session record, restore and
reconcile in `docs/features/session-persistence/CONTEXT.md`; focus intent, post-session note, live
and reconciled completion in `docs/features/session-flow/CONTEXT.md`; settings window and behaviour
toggles in `docs/features/settings-presets/CONTEXT.md`.

## Glossary

- Day attribution — the rule that assigns each completed-session record to exactly one local calendar day: the day that contains the moment the record was stored. For a live completion that moment is the end of the focus; for a reconciled completion it is the relaunch or wake that materialized the record, which can be later than the focus really ended. NOT the day the focus started, and NOT a split of one session across two days.
- Focus portion — the part of one session that is not overtime: its actual duration minus its overtime. For a focus ended early it is the whole actual duration. NOT the planned duration (a focus ended early has a focus portion shorter than planned).
- Focus-time total — the one headline duration the Today view and the worklog report for today. With the overtime-as-focus setting on it is the sum of the focus portions of today's sessions plus the overtime total; with it off it is the sum of the focus portions alone. NOT overtime total (always reported as its own figure, whatever the setting says).
- Overtime-as-focus setting — a persisted preference, on by default, that decides whether overtime is included in the focus-time total (`focusbar_v1_plan.md` R4). It changes how totals are computed when they are read and never alters a stored session. NOT the overtime-enabled behaviour toggle (that one decides whether a focus enters overtime at all).
- Overtime total — the sum of the overtime durations of today's sessions. NOT focus-time total.
- Pomodoro — a completed focus that ran at least its planned duration (it reached zero). NOT session (every completed-session record of the day, including a focus ended early); NOT long-break tally (the engine's live counter towards the next long break, which resets and is not a per-day figure).
- Session — within this feature, shorthand for one completed-session record attributed to today. NOT live session (the in-progress timer, which is never part of today's numbers until it completes).
- Today — the local calendar day, from midnight to midnight in the Mac's time zone at the moment the numbers are read. NOT the last 24 hours, and NOT a day with a custom start hour.
- Today view — the Today side of the popover's two-segment Timer | Today switch: today's summary figures, today's session list and the copy action. NOT the timer side (the focus picker or the running-session controls).
- Worklog — the Markdown text describing today that the copy action places on the clipboard: a dated heading, the summary figures and one worklog line per session. NOT recent-task history (the capped list of task names that feeds autocomplete).
- Worklog line — one session's line in the worklog and in the Today view's session list: the time the session was recorded, its focus portion, its overtime as a separate value when there is any, its focus intent and its post-session note. NOT a start-to-end time range (no start time is recorded).
