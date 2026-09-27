# Troubleshooting: notifications & sound

## I'm not seeing any notifications

FocusBar only asks for notification permission once, the first time you start a focus, and never
prompts again on its own if you decline. Check **System Settings → Notifications → FocusBar** and
make sure notifications are allowed there. FocusBar checks your current permission fresh at every
completion — there's nothing to reset in the app itself once you grant it; the very next completion
after granting will deliver normally.

A completion that happened while FocusBar was asleep or not running (discovered only when you
relaunch or wake the Mac) never sends a notification, by design — see
[`docs/user-guide/notifications.md`](../user-guide/notifications.md)'s "Notifications" section.
That's expected, not a bug: the session is still recorded, and a completed focus is still eligible
for the note prompt.

## I tapped a notification action and nothing happened

If you started or cancelled something else between the notification arriving and tapping it, the
action is treated as stale and does nothing — the engine is already on to whatever you did instead.
This is intentional: acting on a stale notification would silently disturb whatever you're currently
doing. Open the popover to see and control the current state directly.

## I'm not hearing the completion sound

Check the **Mute completion sound** toggle under **Notifications & Sound** in Settings — it's
independent of notification permission, so sound can be muted (or working) regardless of whether
notifications are enabled. If it's off and you still hear nothing, confirm the Mac's own system
volume/mute isn't silencing it — FocusBar plays a standard system sound and never overrides your
system's own audio settings.

## The recent-task autocomplete isn't offering a name I expect

Suggestions only appear once you've typed at least one character, and only show entries whose start
matches what you typed (case-insensitively) — an empty field never shows anything, by design (so a
glance at a shared screen reveals nothing). The list holds at most 20 names; a name used a while ago
may have been evicted by more recent ones. Also check you didn't remove it yourself via the **×** in
Settings' **Recent tasks** list — that removal is permanent.

## A post-session note prompt isn't showing, or shows the wrong one

Only one prompt shows at a time, for the **oldest** unresolved (not-yet-noted, not-yet-skipped)
completed focus — if you expect a different, more recent one, resolve (save or skip) the one
currently shown and reopen the popover. A focus you skipped won't come back; that's permanent by
design. Breaks never get a note prompt — it's a focus-only concept.

**Focuses from before you updated are never prompted for.** If you used FocusBar before this feature
shipped, everything already in your history is excluded — without that cutoff your first popover
after updating would queue one prompt per session you had ever run. This is the expected behavior,
not a bug, and there is no way to note those older focuses.

If you saved a note and it isn't there after relaunching, check whether the popover was showing a
store-warning banner at the time: on a non-durable store the prompt still closes when you save or
skip (so it can't wedge open), but nothing is written to disk.

## See also

- [`docs/user-guide/notifications.md`](../user-guide/notifications.md) — the full feature guide.
- [`docs/features/session-flow/spec.md`](../features/session-flow/spec.md) — the acceptance
  criteria behind every behavior described above.
