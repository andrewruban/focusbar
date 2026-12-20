---
status: Living
updated_at: "2026-12-20"
---

# Domain Context — first-run-onboarding

Feature-scoped terms. The Engineer role and the engine terms (segment, overtime, `FocusSession`)
are canonical in `docs/features/timer-core/CONTEXT.md`; preset, rhythm settings, behaviour toggles,
next-segment application and the settings window in `docs/features/settings-presets/CONTEXT.md`;
local data, reset local data, open at login, approval needed, Dock icon, session in progress and
"stored data not reachable this launch" in `docs/features/app-chrome-settings/CONTEXT.md`; global
shortcut, global shortcuts setting and unavailable shortcut in
`docs/features/global-hotkeys/CONTEXT.md`.

## Glossary

- First launch — a launch in which FocusBar can reach its stored data, finds no local data of any kind and no record that the welcome was finished; the moment right after a reset of local data succeeds counts as one too, without quitting. NOT the first launch of a new version: an Engineer upgrading with any local data — a recorded session, a note, a recent task name, a changed setting or preference — is not on a first launch. NOT a launch whose stored data is not reachable: FocusBar cannot tell an empty history from an unreadable one, so such a launch is never a first launch. Open at login decides nothing: macOS holds it, so it is not local data.
- Welcome — the one short window FocusBar opens on its own, on a first launch only. It says where FocusBar lives and offers four choices — a preset, the Dock icon, open at login, the global shortcuts — and a way to allow notifications. It ends with Start, which applies what the Engineer changed in it, or Skip, which applies nothing. NOT the settings window: every choice it offers is also in the settings window, which stays the place to change them later. NOT a tour: it has one page.
- Welcome finished — the record that the Engineer ended the welcome, with Start, with Skip, or by closing its window. It is local data, so a reset removes it and the welcome comes back. NOT written when FocusBar quits while the welcome is still open: the welcome opens again at the next launch only if that launch is still a first launch — nothing recorded or changed while it was open.
