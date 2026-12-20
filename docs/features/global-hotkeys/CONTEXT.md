---
status: Living
updated_at: "2026-12-20"
---

# Domain Context — global-hotkeys

Feature-scoped terms. The Engineer role and the engine terms (segment, overtime, `FocusSession`)
are canonical in `docs/features/timer-core/CONTEXT.md`; focus intent, post-session note and the
note prompt in `docs/features/session-flow/CONTEXT.md`; settings window and behaviour toggles in
`docs/features/settings-presets/CONTEXT.md`; local data, reset local data, session in progress and
"stored data not reachable this launch" in `docs/features/app-chrome-settings/CONTEXT.md`.

## Glossary

- Global shortcut — a key combination FocusBar acts on while another app is the one the Engineer is using. Each is bound to a physical key position — the keys that carry P and F on a US keyboard — so it survives input-source switches. FocusBar has exactly two: the start/pause shortcut and the finish shortcut. NOT a keyboard shortcut inside FocusBar's own windows (⌘, for settings, Return in a confirmation), which works only while FocusBar is the active app; and NOT a shortcut the Engineer can change — v1 ships fixed combinations.
- Start/pause shortcut — the global shortcut that moves the timer forward without finishing anything: from idle it starts a focus, during a focus or a break it pauses, while paused it resumes, and while resting between segments it starts the next segment. NOT a stop: it never ends or discards a segment.
- Finish shortcut — the global shortcut that ends a focus the way the popover's finishing controls do: a running focus ends early and is recorded as a partial focus, overtime ends and the focus is recorded. It acts only on a second press (see "Press again to finish"). NOT Stop: the finish shortcut never discards a focus, and it does nothing where the popover offers no control that ends and records a focus — during a break, while paused, while resting and while idle.
- Press — one key-down of a global shortcut's letter key with its modifiers held; pressing the letter again counts as a new press even if the modifiers stayed down. NOT a key repeat: holding the combination produces one press, and the keyboard's repeats are ignored.
- Press again to finish — the rule that the finish shortcut's first press only asks, and a second press within two seconds, in the same running focus or the same overtime, finishes. The request lapses at two seconds, on a pause, on the focus reaching zero, and on any start/pause press. NOT a confirmation window: nothing takes the Engineer's focus, and doing nothing simply lets the request lapse.
- Shortcut confirmation — the brief message FocusBar shows after every press of a global shortcut it receives: what the press did (the timer's new state and time), what a second press would do, or why the press did nothing. It does not take the Engineer's focus, cannot be clicked, disappears on its own, and is announced to assistive technology. NOT a notification: it is never kept in Notification Center and needs no notification permission.
- Global shortcuts setting — the one preference this feature adds: whether FocusBar uses its global shortcuts at all. On by default. It is local data, so a reset turns it back on. NOT a per-shortcut switch — both shortcuts are on or both are off.
- Unavailable shortcut — a global shortcut macOS has not let FocusBar use, so pressing that combination does nothing in FocusBar; the settings window names it. NOT a shortcut that is turned off — off is the Engineer's choice, unavailable is not. Available is not a promise that every press arrives: macOS may withhold key presses from every app while another app protects typed text.
- Protected typing — the state in which another app has asked macOS to keep key presses private, such as a password field or a terminal's secure keyboard entry. While it lasts, a global shortcut may not reach FocusBar (whether it does is unverified — a manual check). NOT something FocusBar can detect or override.
