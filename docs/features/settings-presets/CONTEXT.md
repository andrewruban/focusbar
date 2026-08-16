---
status: Living
updated_at: "2026-08-16"
---

# CONTEXT — settings-presets (feature-scoped glossary)

> Feature-scoped terms for `settings-presets`. Project-wide engine terms (`TimerEngine`, `Snapshot`,
> `FocusSession`, `reconcile`, `overtime`, `TimerState`, `AppSettings`, `LatchedSettings`) are
> canonical in `docs/features/timer-core/contracts/public-api.md`; persistence terms (`live
> snapshot`, `restore`, `durable`, the notice-delivery rule) are canonical in
> `docs/features/session-persistence/CONTEXT.md`. This file adds only the settings-layer terms.
> Per-feature entries win on conflict.

## Glossary

- **Engineer** — the single local human user of FocusBar who runs focus sessions from the menu bar.
  The only human role (local, single-user, offline app). NOT an authenticated account — there is no
  login, no multi-tenant identity. Carried unchanged from `session-persistence`.

- **Rhythm settings** — the six values the engine consumes as `AppSettings`: focus duration, short-break
  duration, long-break duration, focuses-before-long-break, overtime-enabled, auto-start-enabled.
  These six, and only these six, are what this feature makes editable and durable. NOT app-chrome
  settings (launch-at-login, Dock icon, menu-bar format) and NOT notification/sound settings — those
  are explicitly out of scope this month. Confused-with: `LatchedSettings` — the engine's *five*-field
  snapshot of the rhythm settings frozen at segment entry (`auto-start-enabled` is deliberately not
  latched; the engine reads it live at each terminal boundary).

- **Preset** — one of exactly three **immutable, named rhythm templates** shipped with the app. A preset
  carries **four numbers only** — focus duration, short-break duration, long-break duration, and the
  focuses-before-long-break threshold:

  | Preset | Focus | Short break | Long break | Focuses before long break |
  |---|---|---|---|---|
  | Deep Work (default) | 50 min | 10 min | 30 min | 3 |
  | Classic | 25 min | 5 min | 15 min | 4 |
  | Sprint | 15 min | 3 min | 15 min | 4 |

  Selecting a preset copies its four numbers into the Engineer's rhythm settings. A preset itself is
  **never edited and never stored** — it is a constant in the app. NOT a user-created profile: there
  is no preset builder in v1 (v1 plan F3, deferred features). Crucially a preset does **not** carry
  overtime-enabled or auto-start-enabled — see *Behaviour toggles*.

- **Behaviour toggles** — overtime-enabled and auto-start-enabled: the two rhythm settings that are
  **independent of any preset** and survive a preset switch untouched. Rationale: overtime is
  FocusBar's signature behaviour, and silently disabling it because the Engineer changed rhythm would
  be a surprise; auto-start is also the one setting the engine reads live rather than freezing at
  segment entry. NOT part of the four-number comparison that decides the active preset.

- **Active preset** — the named preset whose four numbers the Engineer's current rhythm settings still
  match exactly. It is **derived by comparison, not stored as a choice**: if the four stored numbers
  equal Deep Work's, the active preset *is* Deep Work — regardless of how the behaviour toggles are
  set. Confused-with: a stored "selected preset ID" — there is none; storing an identity separately
  from the values is what allows a label to disagree with the numbers behind it.

- **Custom** — the state of the rhythm settings when the four numbers match **no** preset, reached by
  editing any of them in the settings window. It is a **state, not a fourth preset**: it has no stored
  values of its own beyond the rhythm settings themselves, and the Engineer can always return to a
  named preset by selecting it. NOT "a preset the Engineer created" — nothing is created. Toggling
  overtime or auto-start never makes the Engineer Custom.

- **One-shot override** — a focus duration chosen in the pre-start picker that applies to **that one
  focus only** and is never written to the rhythm settings. The next focus is offered the active
  preset's focus duration again. Distinguishes this feature's durable edits (settings window) from
  the ephemeral pick that already shipped in `menu-bar-mvp` (v1 plan R10 — "without creating a new
  preset"). NOT a durable edit; NOT stored anywhere.

- **Next-segment application** — the rule governing when a rhythm-settings change becomes visible:
  a change **never alters a segment already running**, and takes effect at the start of the next
  segment. It follows from the engine latching five of the six settings at segment entry — focus
  duration, short-break duration, long-break duration, the long-break threshold, and overtime-enabled —
  so the running segment is arithmetically fixed the moment it starts. The **exception is
  auto-start-enabled**, which the engine reads live and which therefore takes effect at the next
  **terminal boundary** — a focus running out with overtime off, an overtime being finished, or a break
  running out — never at ending a focus early, converting to a break, or a relaunch. That boundary is
  sooner than "the next segment" but is not "immediate": the UI must name the boundary, not claim the
  toggle applies instantly. Because competitors apply the next-segment rule silently, the visible
  statement of it is this feature's differentiator, not a footnote.

- **Commit-on-close** — the durability boundary for a rhythm edit: fields in the settings window are
  validated inline as the Engineer types (an invalid value is refused immediately and never accepted
  into the staged values), but the accumulated valid edits become durable together **when the settings
  window closes**, not on every keystroke — the same pattern `FocusPickerModel` already uses for the
  one-shot focus-length field (Month 1). "The previously stored rhythm" in AC-03/AC-04 means the rhythm
  as of the last commit-on-close, not a value written mid-edit. AC-10's "the change cannot be made
  durable" refers to this one write, triggered by closing the window — not to a write per field.

- **Settings window** — the separate macOS window (⌘,) that hosts rhythm-settings editing and preset
  selection. FocusBar is a menu-bar agent with no main window and no Dock icon, so this is the app's
  **first real window** and its lifecycle (opening without a Dock icon, focus, closing) is itself
  specified behaviour. NOT the popover — the popover stays the compact session-control surface.
