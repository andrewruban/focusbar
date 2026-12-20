---
status: Draft
owner: "Andrii R"
reviewers: ["Tech Lead"]
updated_at: "2026-12-19"
feature_size: "M"
---

# Test plan — app-chrome-settings

The App section of the settings window — open at login showing macOS's own state, a Dock icon
switch, three menu-bar formats — and a reset that returns FocusBar to a first launch, cannot run
underneath a session, and is all-or-nothing.

The levels below were chosen by the plan's author under the owner's standing instruction to take
the recommended option; they were not confirmed one by one.

## Levels

`sad.md` declares `target_surfaces: [desktop-app]`, so the component and e2e-through-UI tiers apply;
visual-regression is web-only and is dropped.

| Level | Scope | Strategy (generic — no tool names) |
|---|---|---|
| Unit | Pure logic: the title formatter and the accessibility value, the login-state mapping, the reopen / switch-in rule, the preference adapter over a throwaway suite. | In-memory values; a throwaway preferences suite, never the app's real one. |
| Integration | A module against a real dependency it owns: `LocalDataStore` against a real store; the coordinator, the controller, the models and `LocalDataReset` wired together. | An ephemeral real store — on disk in a temporary directory wherever completeness, atomicity or duration is the point. A double stands in for macOS's login-item service and presentation, and a store double is used only to make a write **fail** or to **hold** it, never to stand in for a passing store. |
| Component *(desktop-app)* | The App section and its alerts, tested through their model; the menu-bar item's title and accessibility value. | Host the model, not the AppKit tree: no new test counts AppKit controls (SAD §2). |
| E2E-through-UI *(desktop-app)* | A reset and a format change driven through the composed objects. | Real wiring from `AppComposition`, an on-disk store, doubles for the two macOS services. |
| Load | The numeric rows of spec §6. | The in-process benchmark convention already in this repo's suites. |
| Manual *(real app)* | What the test host cannot show: the Dock icon appearing, a real login launch, real approval in System Settings, VoiceOver. | Run by the owner in the built app; reported as unmeasured until run. |
| Contract | <!-- N/A: no boundary between independently built participants. --> | — |

## AC coverage

| AC (spec.md §5) | Test name (intent-based) | Level | Expected outcome |
|---|---|---|---|
| AC-01 — open at login on/off | turning open at login on shows on and turning it off shows off | integration | With the login double accepting, the model shows the double's state after each change |
| AC-01 | a real login opens FocusBar | manual | FocusBar is running after the next login |
| AC-02 — approval needed | approval needed is shown as its own state with the Login Items action | integration | The model shows approval needed, never on; the action opens the Login Items pane (double records it) |
| AC-02 | approving in System Settings shows on at the next showing | integration + manual | The double moves to on; the next refresh shows on |
| AC-03 — macOS refuses | a refused change shows macOS's state and says so | integration | The state the double still holds, a plain message, no other setting changed |
| AC-04 — changed outside FocusBar | every showing reads macOS again | integration | Over every double state, on open, bring-forward and return-to-app: 0 mismatches; any unknown report shows off |
| AC-05 — Dock icon | the Dock switch is applied before the choice returns and remembered | integration | The presentation double records the switch; the preference round-trips; a running session's state is unchanged |
| AC-05 | the presentation is applied in the test host | e2e-through-UI | The app's presentation mode read back equals the choice |
| AC-05 | the Dock icon appears within one second | manual | Observed in the built app |
| AC-06 — Dock click and switch-in | reopen shows the settings window | unit | The rule answers show for reopen in both presentations |
| AC-06 | switch-in with no window open shows the settings window, a menu-bar click does not | unit | The rule answers show only with no visible window, launch finished and no marked click |
| AC-06b — start with the Dock icon on | launch applies the stored presentation without activating | integration + manual | The presentation double records apply-without-activate; at a real login focus stays where it was |
| AC-07 — format | the item is drawn in the chosen format within one second, in every state | unit + integration | State × format matrix; with an injected clock the redraw lands within one second |
| AC-07 | each narrower format says what it hides | component | The section's descriptions for time only and icon only |
| AC-08 — overtime distinct, same announcement | overtime is distinct without colour in every format | unit | Signed time, or the overtime symbol in icon only |
| AC-08 | the announced label and value are identical across formats | unit + manual | Identical for every state; VoiceOver checked in the built app |
| AC-09 — reset happy path | the confirmation names the three counts, zeros included, with cancel as default | component | Counts equal the seed; the default button is cancel and takes Return |
| AC-09 | a confirmed reset leaves the first-launch state without a relaunch | e2e-through-UI | Store empty; preferences equal a fresh install after its first launch; timer idle; default rhythm; Dock off; default format; open at login off; Today empty; no recent task names |
| AC-09 | every stored kind is removed | integration | An on-disk store with every kind of the current schema holds none afterwards |
| AC-10 — cancel | cancelling or closing the confirmation changes nothing | integration | Store, preferences and login double unchanged |
| AC-11 — session in progress | reset is refused before confirmation in focus, overtime, break and paused | integration | Refusal outcome with the rule named; no confirmation offered; nothing removed |
| AC-11 | reset from rest clears the cycle position | integration | After success the timer is idle |
| AC-12 — session starts meanwhile | a session in progress at confirmation refuses the reset | integration | Refusal; nothing removed |
| AC-12 | a session recorded while the confirmation was open is removed | integration | Store empty after success |
| AC-12 | no session can start during the reset | integration | Each starting command refused while the latch is held; Pause and Stop still work |
| AC-13 — reset fails | a failed removal changes nothing | integration | Every row, every preference and the login double unchanged; the latch released; a start succeeds afterwards |
| AC-13 | a failed save on disk removes no row | integration | With the save induced to fail on an on-disk store, every row is present (unmeasured if no failure can be induced) |
| AC-13 | writes issued during a failed reset are replayed | integration | A note save, a task-name retry and a mute write issued while the latch is held land after the failure |
| AC-14 — data not reachable | reset is refused in a launch without the store | integration | Refusal with the explanation; no confirmation; nothing reported as reset |
| AC-14 | reset is refused until the launch restore has finished | integration | Refusal naming that FocusBar is still opening its data |
| AC-15 — staged rhythm edits | an open window shows the default preset at once and closing it saves no old edit | integration | Field text and staged values are the default preset's; the commit on close carries the default; an edit after the reset is saved |
| AC-16 — macOS refuses to turn login off | the reset stands and the login state is reported separately | integration | Store empty; outcome "done, open at login still on" with where to change it |
| AC-17 — opened again while running | reopen brings the settings window forward without disturbing a session | unit + integration | The rule answers show; the session state is unchanged |

## Edge cases and error paths

| Case | Expected outcome |
|---|---|
| The latch is taken and a step throws | The latch is released and held writes are replayed |
| A wake arrives while the latch is held | Realignment runs after release, never during the removal |
| A state change arrives while the latch is held | No snapshot is written |
| An unknown value is stored as the format | The default format is shown |
| A reopen arrives before the settings window exists | Nothing happens; a later reopen works |

## Integration strategy

- **Store:** a real SwiftData store in a temporary directory, created per test and removed after it;
  the on-disk rows are where completeness, atomicity and duration are measured. Seeds come from the
  existing test builders, extended with one row of every kind of the current schema.
- **Preferences:** a throwaway suite per test, removed after it. The app's real suite is never
  touched by a test.
- **macOS services:** doubles for the login-item service and the presentation; the real adapters
  are covered by a thin mapping test and the manual checks.
- **Cleanup boundary:** per test.

## Load

| §6 row | Scenario | Metric and threshold |
|---|---|---|
| Reset duration | on-disk store of 10 000 sessions, 10 000 notes and 500 recent task names; one warm-up, then at least 20 iterations, re-seeding before each | p95 ≤ 2 s on the CI runner |
| Format change visible | a format change while the timer ticks, injected clock | ≤ 1 s from the choice to the title the item is given |
| Popover open | the popover-open path with counting doubles | 0 additional reads of stored data and 0 login-service queries |

Measured with the in-process benchmark convention the repo already uses; a figure taken on a
developer machine is reported as such and does not close the row.

## CI placement

Unit, integration, component and the two counting rows run on every pull request through the gate
(`make vet && make test`). The reset-duration benchmark runs in the same suite on the CI runner.
The manual rows are run by the owner in the built app before release and reported in the part
report as run or unmeasured.
