---
status: Draft
owner: "Andrii R"
updated_at: "2026-12-20"
feature_size: "M"
---

# Test plan — first-run-onboarding

> Spec: [spec.md](./spec.md) §5, §6 · Design: [sad.md](./sad.md) §5, §6, §8, §10 · Tasks:
> [tasks.json](./tasks.json). Levels chosen by the author under the owner's standing instruction
> (2026-12-17), not by the owner.

## Levels

- **unit** — pure rules with no system service: the first-launch decision over its facts, the
  preference presence check, the welcome model's diff against its opening snapshot, the login rule,
  the session-in-progress line, the activation rule, the permission-state mapping.
- **integration** — the app's own collaborators together in the test host: the real settings owners
  (`SettingsController`, `SettingsFormModel`, `AppChromeSettingsModel`,
  `GlobalShortcutsSettingsModel`), the real `SessionController`, the real
  `SessionPersistenceCoordinator` over a throwaway on-disk store, with every macOS service replaced
  by a double (preferences in a throwaway suite or in memory, login item, Dock presentation,
  shortcut registrar, notification centre, window activation).
- **component** — the welcome view and its window controller, tested through their model, the
  hosted view tree and the window's own properties; no window is ordered on screen.
- **e2e-through-UI** — the real app, driven by hand on a clean macOS user account (the test host
  cannot launch the app as a first launch, take focus from other apps, show macOS's own permission
  or login prompts, or run VoiceOver); reported as unmeasured until run.

## Coverage

| AC | Test | Level | Task |
|---|---|---|---|
| AC-01 | the welcome names where FocusBar lives and the three ways back: the Dock icon, the global shortcuts, opening it again | component | T6 |
| AC-01 | the presets list Classic, Deep Work and Sprint with their focus and break lengths, the in-effect one selected | component | T6 |
| AC-01 | the opening snapshot reads Deep Work, Dock off, open at login as macOS reports it (approval needed counts as on), shortcuts on | unit | T4 |
| AC-01 | every control carries a label and a value; Start is the default action, Skip the cancel action | component | T6 |
| AC-01 | the whole welcome fits 1280 × 800 points less the menu bar | component | T6 |
| AC-01 | the presenter shows the window and activates the app once, at launch | integration | T8 |
| AC-01 | the welcome window is key within 1 s of the launch restore returning | integration | T10 |
| AC-01 | the welcome takes focus over other apps on a real first launch; VoiceOver reads each control | e2e-through-UI | T11 (manual) |
| AC-02 | Start applies exactly the choices whose value differs from the opening snapshot | unit | T4 |
| AC-02 | a changed preset commits its four numbers through the settings commit, keeping the behaviour toggles, and applies under next-segment application | integration | T4 |
| AC-02 | a changed Dock icon is saved and the presentation applied before Start returns | integration | T4 |
| AC-02 | changed shortcuts are saved and both combinations taken or released before Start returns | integration | T4 |
| AC-02 | Start with nothing changed writes no setting, preference or login item | integration | T4 |
| AC-02 | a Start where everything took effect records the welcome finished and opens no other window | integration | T8 |
| AC-03 | Skip, Escape and closing the window each end the welcome with nothing applied | unit + component | T4, T7 |
| AC-03 | every way of ending writes 0 settings, preferences or login items and makes 0 permission requests | integration | T4 |
| AC-03 | every way of ending records the welcome finished | integration | T8 |
| AC-04 | the permission state maps "not asked" to the button, allowed to on, denied to off with where to change it | unit | T3 |
| AC-04 | the welcome's request makes exactly one authorization request and spends the launch's one-shot, so a later focus start asks nothing | unit | T3 |
| AC-04 | without the button the welcome makes no request, and the next focus started from the popover asks — also while the welcome is open | integration | T5 |
| AC-04 | an answer macOS already has is shown with no button | unit | T5 |
| AC-04 | macOS's own request appears and the row follows the answer | e2e-through-UI | T11 (manual) |
| AC-05 | macOS is asked only when the switch at Start differs from both the opening state and the state macOS reports at Start | unit | T5 |
| AC-05 | approval needed or refused at Start is reported as not taken effect, and the settings window opens with the login message | integration | T5, T8 |
| AC-05 | Skip, Start with the switch untouched, and a launch never register a login item | integration | T5, T8 |
| AC-05 | macOS's own approval flow for open at login | e2e-through-UI | T11 (manual) |
| AC-06 | the decision shows the welcome exactly when every fact says first launch, over the whole fact matrix | unit | T2 |
| AC-06 | the preference presence check counts each Engineer preference even at its default value, and ignores the note-prompt bookkeeping and the welcome record | unit | T2 |
| AC-06 | the welcome record is listed for the reset to clear | unit | T2 |
| AC-06 | the store reports no record when empty or holding only the live snapshot, and a record for each other kind of the current schema | integration | T1 |
| AC-06 | the coordinator's record read throws in a launch whose store is not durable | integration | T1 |
| AC-06 | in an unreachable-store launch nothing is shown and nothing is recorded | integration | T8 |
| AC-06 | a quit with the welcome open records nothing, and the next launch shows it again only while it is still a first launch | integration | T8 |
| AC-06 | open at login off, on or waiting for approval decides nothing | integration | T8 |
| AC-07 | a rhythm commit that fails leaves the preset in effect for this launch, applies the other choices and reports the rhythm as not saved | integration | T5 |
| AC-07 | the welcome record is kept and the settings window opens carrying the rhythm notice, and the login message too when both failed | integration | T8 |
| AC-08 | while the welcome is open, a reopen and a switch-in target the welcome, the own menu-bar click targets nothing | unit | T8 |
| AC-08 | bringing the welcome forward keeps the choices made so far | component | T7 |
| AC-08 | while the welcome is open the settings command still opens the settings window | integration | T10 |
| AC-09 | the session-in-progress line shows for a focus, overtime, a break and a paused segment, and not when idle or resting; it follows the timer | unit | T5 |
| AC-09 | Start with another preset during a focus keeps the running segment's length and gives the next segment the preset's | integration | T5 |
| AC-10 | a successful reset calls back once its outcome message is dismissed; a failed or refused one does not | unit | T9 |
| AC-10 | after the call back the welcome opens with the defaults now in effect and open at login as macOS reports it | integration | T8, T10 |
| AC-11 | an unavailable combination is named with the settings window's text | component | T6 |
| AC-11 | the switch turned off and Start release both combinations and the settings section then shows it off | integration | T4 |
| AC-12 | a setting changed in the settings window while the welcome is open keeps its value unless the same choice was changed in the welcome | integration | T4 |
| AC-12 | a preset changed in the welcome replaces unsaved rhythm edits in the open settings window; otherwise they stay for the window to save | integration | T4 |
| AC-13 | a launch holding any local data from an earlier version shows no welcome and changes nothing | integration | T8 |

Error and authorization ACs each have their own rows: AC-04 and AC-05 (authorization), AC-07
(error).

## Integration strategy

The test host is the app itself. Integration tests build the real `SessionController` and
`SessionPersistenceCoordinator` over a throwaway on-disk store in a temporary directory, removed after
each test, as the existing composition and reset tests do (`makeTestContainer(at:)`,
`ScriptedLocalDataResetter`); FocusData's own tests use the package's on-disk container helper. Seed
data is written through the real adapters — a recorded session, a note, a recent task name, a sound
or worklog preference, a settings row, a live snapshot — so the record read sees what production
would. macOS services are doubles in `App/FocusBarTests/Support/`: `FakeLoginItem`,
`RecordingPresentation`, `RecordingShortcutRegistrar`, `FixedKeyLabelProvider`, a fake notification
centre that counts requests, and a recording activation closure so no test activates the test host or
orders a window front. The preferences domain is a `ThrowawayAppChromePreferences` suite (discarded
after each test) wherever presence matters, and `InMemoryAppChromePreferences` elsewhere. No store is
mocked.

## Load / budgets

The spec's numeric NFRs are latency budgets, not throughput; each is an in-suite benchmark on the CI
runner, printing a `BENCH` line, with the developer-machine figure reported as such:

- welcome shown: from the launch restore returning to the welcome window key, ≤ 1 s, through the
  launch wiring with a recording window factory and an injected clock (T10);
- decision on a launch that is not a first launch: ≤ 20 ms p95, one warm-up then at least 20
  iterations, on an on-disk store holding a recorded session, with the store read off the main thread
  (T10);
- Start applied: every changed choice in effect ≤ 1 s from Start, timed around `start()` over an
  on-disk store with every choice changed (T5).

## CI placement

Every suite above except e2e-through-UI runs in `make test` on every PR and on the CI runner. The
manual e2e-through-UI rows are run on a clean macOS user account before the `v1.0.0` tag and
reported in the part report's §8 as unmeasured until then.
