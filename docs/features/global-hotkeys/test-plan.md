---
status: Draft
owner: "Andrii R"
updated_at: "2026-12-20"
feature_size: "M"
---

# Test plan — global-hotkeys

> Spec: [spec.md](./spec.md) §5, §6 · Design: [sad.md](./sad.md) §6, §8, §10 · Tasks:
> [tasks.json](./tasks.json). Levels chosen by the author under the owner's standing instruction.

## Levels

- **unit** — pure rules with no system service: the press filter, the press interpreter, the
  confirmation model's lifetimes, labels from a fixed provider, origin rules.
- **integration** — the app's own collaborators together in the test host, with every macOS
  service replaced by a double (registrar, key labels, confirmation presenter, notification centre)
  and the real `SessionController`, coordinator and an on-disk throwaway store where a flow writes.
- **component** — a settings or popover model and its view state, tested through the model.
- **e2e-through-UI** — the real app, driven by hand (the test host cannot deliver a system-wide
  key press or show a panel over another app); reported as unmeasured until run.

## Coverage

| AC | Test | Level | Task |
|---|---|---|---|
| AC-01 | start/pause from idle starts the stored length with the draft name and empties the draft | integration | T9 |
| AC-01 | start/pause pauses a focus and a break, resumes a paused one, starts the next segment | unit + integration | T4, T9 |
| AC-01 | a start refused by the latch keeps the draft | integration | T9 |
| AC-02 | a second finish press within 2 s ends a running focus early and records a partial focus | integration | T9 |
| AC-02 | a second finish press in overtime records the focus with its overtime | integration | T9 |
| AC-02 | a single finish press lapses after 2 s with no change | unit | T4, T7 |
| AC-03 | every received press shows one confirmation naming focus or break, replaced by a newer one | unit + integration | T7, T9 |
| AC-03 | the confirmation lasts 2 s and is announced; the panel never becomes key or main | unit | T7 |
| AC-03 | a press from another app shows the confirmation over a full-screen app on the pointer's display | e2e-through-UI | T13 (manual) |
| AC-04 | every state without a matching popover control refuses with its reason and changes nothing | unit | T4 |
| AC-04 | no interpreter output is outside validActions for any state | unit | T4 |
| AC-05 | held-key repeats are one press; a re-pressed letter is a new press | unit | T1 |
| AC-05 | a pending finish lapses at 2 s, on a pause, on the roll into overtime, on a start/pause press, on a new segment | unit | T3, T4 |
| AC-05 | the "press again" confirmation is dismissed at the lapse | integration | T9 |
| AC-06 | the switch defaults on, saves at once, lists both shortcuts with labels and the second-press note | component | T10 |
| AC-06 | off releases both combinations, on claims them, within one handling | integration | T9 |
| AC-06 | popover controls carry the combination only while it is on and available | component | T11 |
| AC-07 | a refused combination and a system-shortcut clash show unavailable with the reason; the other stays available | integration | T9, T10 |
| AC-07 | no combination is ever shown available while not held, over every registrar outcome | integration | T9 |
| AC-08 | no key-event global monitor or event tap exists in the app sources | unit | T5 |
| AC-08 | the settings section states that shortcuts may not work during protected typing | component | T10 |
| AC-08 | no permission prompt; whether a password field and secure keyboard entry withhold presses (records the fact the "may not work" texts hedge) | e2e-through-UI | T13 (manual) |
| AC-09 | no combination is claimed before the launch restore completes | integration | T12 |
| AC-09 | the terminate path releases both combinations | integration | T12 |
| AC-09 | a press during a pending wake realignment is applied after it; one still waiting after 2 s is refused | integration | T8, T9 |
| AC-10 | a shortcut start during a reset is refused with the reset reason | integration | T9 |
| AC-11 | a successful reset turns the switch on and re-claims; a failed one leaves it | integration | T12 |
| AC-12 | in an unreachable-store launch the switch is remembered and the shortcuts are claimed | integration | T12 |
| AC-13 | a shortcut-origin focus requests no permission; the next command-origin focus does | unit + integration | T2 |
| AC-14 | a shortcut that leaves a focus running carries the history notice for 4 s when the store is not durable | integration | T9 |
| AC-15 | labels follow the Latin layout and fall back to the US letter; key codes never change | unit | T1, T6 |
| AC-15 | switching to a non-Latin input source keeps the shortcuts working | e2e-through-UI | T13 (manual) |

Error and authorization ACs each have their own rows: AC-07 (error) and AC-08 (authorization).

## Integration strategy

The test host is the app itself. Integration tests build the real `SessionController` and
`SessionPersistenceCoordinator` over a throwaway on-disk store in a temporary directory, removed
after each test, as the existing composition tests do; macOS services are replaced by doubles in
`App/FocusBarTests/Support/` (a recording registrar that grants, refuses or reports a clash and
counts held combinations; a fixed key-label provider; a recording confirmation presenter; an
injected clock). The preferences domain is an in-memory `AppChromePreferenceStoring` per test. No
store is mocked.

## Load / budgets

The spec's numeric NFRs are latency budgets, not throughput; each is an in-suite benchmark on the
CI runner, one warm-up then p95 over at least 20 iterations, printing a `BENCH` line:

- press handled to new state shown: p95 ≤ 100 ms over 20 presses through `GlobalShortcutController`
  with the recording registrar (T9);
- taking both combinations at launch: ≤ 20 ms on the main thread (T9).

Both run behind the recording registrar, so they time FocusBar's own share: the system service's
delivery of a press and `SystemHotKeyRegistrar`'s real registration and clash check are outside the
spans and stay unmeasured until the real-app check (review 2026-12-20, F6).

## CI placement

Every suite above except e2e-through-UI runs in `make test` on every PR and on the CI runner. The
manual e2e-through-UI rows are run before ship and reported in the part report's §8.
