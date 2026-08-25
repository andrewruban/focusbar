# Presets & rhythm settings

FocusBar ships three named working rhythms, plus the ability to tune any of them to your own
numbers. This page covers what each preset offers, how edits take effect, and what the app tells
you when something can't be saved.

## The three presets

| Preset | Focus | Short break | Long break | Focuses before a long break |
|---|---|---|---|---|
| **Deep Work** (default) | 50 min | 10 min | 30 min | 3 |
| **Classic** | 25 min | 5 min | 15 min | 4 |
| **Sprint** | 15 min | 3 min | 15 min | 4 |

Open Settings from the popover's **Settings…** button, or with **⌘,** while FocusBar is the active
app, and click a preset name to adopt its four numbers immediately. Two toggles — **Overtime** and
**Auto-start next segment** — are independent of every preset: switching presets never changes them.

## Tuning a rhythm

Edit any of the four numbers directly in Settings. As soon as your numbers stop matching a named
preset exactly, the app shows your rhythm as **Custom** — there's always a labelled way back to a
known-good preset with one click.

A duration must be a positive number of minutes (fractional values are fine — e.g. `12.5`); the
focuses-before-a-long-break count must be a whole number, at least 1. Invalid entries are refused
inline with a plain-language explanation, and your previously saved rhythm is left untouched.

## When a change takes effect

FocusBar never rewrites a segment that's already running:

- A duration, the long-break threshold, or the **Overtime** toggle changes apply from your **next**
  focus or break. The settings window says so while the change is pending.
- The **Auto-start** toggle applies **at the next boundary** the timer would carry itself into the
  following segment — sooner than a duration change, since it's the one setting FocusBar reads live.

## A one-off longer or shorter focus

The duration picker before starting a focus lets you run a single session at a different length
without touching your saved rhythm. That length applies to that one focus only — the very next
focus after it offers your stored duration again.

## If something can't be saved

If your rhythm can't be written to disk, or your history can't be opened at launch, FocusBar tells
you plainly and distinguishes the two: a rhythm-save failure never reads as a warning about your
current session, and vice versa. The app keeps working in memory for that launch either way — a
focus can still be started and the rhythm can still be edited. If a save keeps failing, the settings
window stays open just long enough to show you that — closing it again always works, even if the
edit itself couldn't be made durable.

## See also

- [`docs/features/settings-presets/spec.md`](../features/settings-presets/spec.md) — the full
  acceptance criteria this page summarizes.
