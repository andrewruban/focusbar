---
status: Draft
owner: "Andrii R"
reviewers: ["Tech Lead", "Security Lead"]
updated_at: "2026-12-20"
feature_size: "M"
target_surfaces: []
---

# Software Architecture Document — global-hotkeys

## 1. Introduction and goals

**Intent.** Give FocusBar two fixed global shortcuts — start/pause (Control-Option-Command with the
US-P key) and finish (the same with the US-F key) — that work while another app is active, on by
default and switched off together in the settings window (spec §1, §2). A shortcut only ever issues
a command the popover offers in the current state; finish takes a second press in the same segment;
every press FocusBar receives shows a brief confirmation that does not take focus and is announced
to assistive technology. FocusBar asks for no permission and never receives any key press but its
own two combinations.

**Top-3 quality goals (1-liners; full scenarios in §10):**

1. **Private and permission-free by construction** — FocusBar receives only its two combinations,
   requests no permission, and holds neither combination once the switch is off or the app has
   quit.
2. **No press leaves the timer in a state the Engineer did not choose** — a shortcut does only what
   the popover offers, finish cannot happen from one press, a held key or a press that lands in a
   different segment, and presses never race the launch restore or the wake realignment.
3. **Every received press is answered at once** — the new state, the pending second press or the
   reason for a refusal is on screen and spoken within the press budget, whatever the menu-bar
   format and over full-screen apps.

**Stakeholders.**

| Role | Interest | Sign-off owner? |
|---|---|---|
| Engineer | Drives the timer from the keyboard without leaving the current app, and trusts the shortcuts with privacy and other apps' combinations | No |
| Tech Lead | SAD approval; keeps the frozen engine contract, the single path to the store and the notification-permission rule intact | Yes |

**Who decided what.** The owner's standing instruction of 2026-12-17 is to take the recommended
option at every decision in this pipeline; the owner's only input to this feature is "делай
global-hotkeys" on 2026-12-20. Every decision in this document and its ADRs was taken by the
document's author as the recommended option and has **not** been reviewed by the owner. The ADRs
name "the author, under the owner's standing instruction" as decider.

