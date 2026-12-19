---
status: Living
updated_at: "2026-12-19"
---

# Domain Context — app-chrome-settings

Feature-scoped terms. The Engineer role and the engine terms (segment, overtime, `FocusSession`)
are canonical in `docs/features/timer-core/CONTEXT.md`; completed-session record, restore and
the live snapshot in `docs/features/session-persistence/CONTEXT.md`; focus intent, post-session
note and recent-task history in `docs/features/session-flow/CONTEXT.md`; settings window, rhythm
settings and behaviour toggles in `docs/features/settings-presets/CONTEXT.md`; the overtime-as-focus
setting in `docs/features/today-worklog/CONTEXT.md`.

## Glossary

- App-chrome settings — the three preferences that decide how FocusBar presents itself on the Mac rather than how a session runs: open at login, Dock icon and menu-bar title format. NOT rhythm settings (app-chrome settings never change a running or future segment) and NOT notification or sound settings.
- Open at login — the preference that has macOS start FocusBar when the Engineer logs in. Its truth lives in the system, not in FocusBar: the Engineer can change it in System Settings without opening FocusBar, and the system can require the Engineer's approval before it takes effect. FocusBar shows the state the system reports, never a remembered wish. NOT "restore the last session on launch" — restoring a running session happens on every launch, however FocusBar was started.
- Approval needed — the state of open at login in which the Engineer has asked for it but macOS will not start FocusBar at login until the Engineer allows it in System Settings. NOT "on" and NOT "off": FocusBar names it as its own state.
- Dock icon — the preference, off by default, that shows FocusBar in the Dock and the app switcher in addition to the menu bar. Off is today's behaviour: a menu-bar-only app. NOT hiding the menu-bar item — the menu-bar item is always shown in this feature.
- Menu-bar title format — the preference that decides what the menu-bar item shows: icon and time (default, today's look), time only, or icon only. It changes only what is drawn in the menu bar; what assistive technology announces for the item is the same in every format. NOT the popover's content.
- Local data — everything FocusBar has stored on this Mac: completed-session records, post-session notes, recent-task history, the live snapshot of a session, rhythm settings, notification and sound preferences, the overtime-as-focus setting, the Dock icon and menu-bar title format preferences, and the note-prompt bookkeeping. Open at login is not local data — macOS holds it — but a reset turns it off as well. The notices queued for the next launch (the restore notice, the write-failure notice) live with the live snapshot and are local data. NOT anything outside FocusBar's own records — notifications already delivered to Notification Center, text the Engineer copied to the clipboard, and what macOS remembers for the app on its own (where the Engineer dragged the menu-bar item, the settings window's size and position) are not local data, so a reset never moves the menu-bar item.
- Reset local data — the one destructive action in the product: after an explicit confirmation it removes all local data and returns FocusBar to the state of a first launch, without the Engineer having to quit and reopen it. It is all-or-nothing: either everything is removed or nothing is. NOT clearing recent-task history (that is the narrower action `session-flow` already ships).
- Showing the settings window — any Engineer action after which the settings window is in front: opening it (⌘, or the menu), bringing it forward from the Dock, the app switcher or by opening FocusBar again, or returning to FocusBar from another app while the window is open. Each showing re-reads open at login from macOS. NOT the window merely staying on screen while the Engineer works in another app.
- Session in progress — a focus, overtime, break or paused segment: any state in which a timer is counting or frozen mid-segment. Resting between segments (waiting for the Engineer to start the next one) and idle are not a session in progress. NOT a completed session.
- Stored data not reachable this launch — the state of a launch in which FocusBar could not open its stored data and runs on what this launch records only, saving nothing for the next one (`settings-presets` AC-11). What is on disk is untouched and may be reachable again after FocusBar is quit and opened. NOT an empty store — the history may well exist; FocusBar just cannot read or remove it.
