# Notifications, sound & focus intent

FocusBar can tell you when a focus or break ends, play a calm sound at every completion, remember
recent task names for autocomplete, and prompt you — gently — for a one-line note once a focus
wraps up. This page covers all four.

## Typing what you're working on

The focus picker's task field is optional, always. Typing at least one character offers up to 5
suggestions from your recent tasks, most-recently-used first, matched by prefix and
case-insensitively — type `"de"` and both `"Deep work"` and `"design review"` show up. Selecting a
suggestion fills the field with its exact spelling; you can also keep typing your own.

A focus you cancel or end early before it completes leaves no trace in that history, no matter what
you typed. Completing one you started manually does add its name — recording your **own** typed
name, never an inherited one (see below).

### Chained focuses inherit the name

When a focus chains straight into another — via **Start Next** or auto-start, across any number of
breaks in between — the chained focus displays the same name you typed for the focus that started
the chain, unedited. It stays that way until you manually start a focus with a different name, or a
blank one. Editing your saved rhythm mid-chain never touches the inherited name — they're
independent.

### Managing your recent-task list

Open Settings and find **Recent tasks** under **Notifications & Sound**. Tap the **×** next to any
entry to remove just that one — every other entry, and every session you've already completed under
that name, is unaffected.

## Notifications

The first time you start a focus, FocusBar asks for notification permission once. If you decline,
it never asks again on its own — everything else (sound, the note prompt, focus intent) keeps
working exactly as before.

When permission is granted, a focus or break completing while FocusBar is running and tracking it
sends you a notification with the action the popover would offer right then — **Start Break**,
**Start Next**, **Finish**, or **Convert to Break**. Tapping it does exactly what tapping the
matching popover button would. If auto-start has already begun the next segment by the time the
notification arrives, it's informational only — there's nothing left to start, so no button shows.
The same happens if you've already moved on some other way (started or cancelled something else)
by the time the notification is ready to send — it still tells you the previous one finished, just
without buttons that would no longer do anything.

A notification tied to a session that's no longer current — because you started or cancelled
something else in the meantime — is a no-op if tapped; it simply clears.

Notifications never fire for a focus or break FocusBar only discovers after the fact (the app was
asleep or closed when it finished) — that session is still recorded normally, and it's still
eligible for the post-session note prompt below.

## Sound

FocusBar plays a short, calm sound whenever a live focus or break completes — independent of
whether a notification was delivered, or whether you've granted notification permission at all. A
delivered notification never carries its own sound, so the two never double up.

Mute it under **Notifications & Sound** in Settings — turning the toggle on silences every future
completion until you turn it off again.

## The post-session note

Opening the popover after one or more completed focuses haven't been noted yet offers exactly one
prompt at a time, for the oldest of them. Type up to 200 characters and save, or skip — a skip is
permanent for that focus; the prompt never returns for it. Once you resolve one, the next-oldest
unnoted focus's prompt, if any, is offered the next time you open the popover. A note you've already
attached survives being reconciled again later (e.g. a sleep/wake cycle revisiting an
already-recorded session) — it's never lost or silently overwritten.

**If you already used FocusBar before this feature shipped:** focuses you completed before the
update are never prompted for. Only focuses completed from the update onward are offered a note —
otherwise your first popover after updating would queue one prompt per session in your whole
history. There is no way to note a focus from before the update.

If the store has fallen back to a non-durable mode, the popover warns you — but which warning you
see first depends on what has happened since launch. At first the banner says your history couldn't
be opened. As soon as FocusBar tries to save a note, a task name or a sound setting in that state,
it switches to **"Your note, task name, or sound setting couldn't be saved."** A focus you started
with a task name that then ran its full length is one such save: FocusBar records the name as that
focus ends — not when you start it, and not for a focus you end early. If that has happened since
launch, it is the banner you will already see when the note prompt appears (unless you dismissed
it); otherwise you will see it right after you press Save or Skip. Saving or
skipping still closes the prompt so it isn't stuck on screen — but the note is discarded immediately
either way. Nothing is stored, not even for this launch.

Neither banner mentions quitting. Treat either one as the signal: while you see it, anything you
type is not being saved.

## See also

- [`docs/features/session-flow/spec.md`](../features/session-flow/spec.md) — the full acceptance
  criteria this page summarizes.
- [`docs/troubleshooting/notifications.md`](../troubleshooting/notifications.md) — what to do if a
  notification, the sound, or a note isn't behaving as expected.
