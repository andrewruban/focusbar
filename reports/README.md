# Reports index — send status

Tracks whether each part's report has been sent (to whoever the reports go to) — kept as **one
table here**, not in folder names, so marking a part sent never touches a path any other file
links to. Update this file when you send a part; nothing else needs to change.

The **Content** column below is the short version; each part also has its own `SUMMARY.txt` (1–3
plain-text sentences) for a scan without opening the full report.

| Part | Feature | Version | Content | Status | Sent |
|---|---|---|---|---|---|
| [part1](part1/) | Menu-bar MVP | `v0.1.0` | Standalone legacy patch | ✅ Sent | — |
| [part2](part2/) | Session persistence | `v0.2.0` | Standalone legacy patch | ✅ Sent | — |
| [part3](part3/) | Settings presets | `v0.3.0` | Foundation patch + original full report | ✅ Sent | 2026-08-31 |
| [part4](part4/) | Settings presets | `v0.3.0` | Production integration patch | ✅ Sent | 2026-09-13 |
| [part5](part5/) | Settings presets | `v0.3.0` | Render-site verification patch | ✅ Sent | — |
| [part6](part6/) | Settings presets | `v0.3.0` | Controller/composition verification patch | ✅ Sent | 2026-11-05 |
| [part7](part7/) | Settings presets | `v0.3.0` | Remaining focused verification patch | ✅ Sent | — |
| [part8](part8/) | Session flow | `v0.4.0` | Notifications, sound, focus intent, post-session note: one squashed feature patch | ✅ Sent | 2026-12-07 |
| [part9](part9/) | Gate repair | — (after `v0.4.0`) | Settings-form tests take their button count from a host probe; no production change | ⏳ Not sent | — |
| [part10](part10/) | Today view & worklog | `v0.5.0` | Today side in the popover, Copy as Markdown, overtime setting, `SchemaV4`: one squashed feature patch | ⏳ Not sent | — |
| [part11](part11/) | Today view & worklog — test repair | `v0.5.0` | Two Today-side tests wait for the sleeper double's parked wait before firing it; no production change | ⏳ Not sent | — |
| [part12](part12/) | Real-app fixes | `v0.5.0` | Five defects the first runs of the real app found: Today list height, quitting (popover control, ⌘Q, right-click menu), settings window width, popover position, closing on an outside click | ⏳ Not sent | — |
| [part13](part13/) | Carried debts | — (after `v0.5.0`) | The exit flush waits for a note being saved; the store open at launch is bounded at 10 s; `MARKETING_VERSION` 0.5.0 | ⏳ Not sent | — |
| [part14](part14/) | Carried debts | — (after `v0.5.0`) | The note prompt reads note status in one call per popover open; a task name that failed to save is retried on the next open | ⏳ Not sent | — |
| [part15](part15/) | `app-chrome-settings` | Month 6 (`v1.0.0`), unreleased | The settings window's App section: open at login, Dock icon, menu-bar format, and "Reset local data" behind a latch and a coordinator hold; two review rounds, PASS | ⏳ Not sent | — |
| [part16](part16/) | `global-hotkeys` | Month 6 (`v1.0.0`), unreleased | Two system-wide shortcuts (⌃⌥⌘P start/pause/resume, ⌃⌥⌘F twice to finish), their confirmation and settings section; no permission; three review rounds, PASS | ⏳ Not sent | — |
| [part17](part17/) | `first-run-onboarding` | Month 6 (`v1.0.0`), unreleased | The welcome on a first launch: where FocusBar lives, preset, Dock icon, open at login, global shortcuts, notifications button; never on an upgrade, back after a reset; four review rounds, PASS | ⏳ Not sent | — |

**Sent** column: fill in the date you actually sent it (`2026-08-31`, etc.) when you flip a row to
✅. Left blank above for part1/part2 since the exact date isn't tracked yet — fill in if it matters.

Parts 8–14 continue the sequence, one commit each on a `report/…` branch: part 8 applies after
part 7, part 9 after part 8, part 10 after part 9, part 11 after part 10, part 12 after part 11,
part 13 after part 12, part 14 after part 13.
Each gate is `make test`.

Parts 3–7 are an ordered patch sequence for `settings-presets`. Part 3 has already been sent;
send **Part 4 next**, then Parts 5, 6, and 7 in that order. Each folder has a canonical
`patches/partN.patch`, its own [`PATCH.md`](part4/PATCH.md), and a standalone report. Apply with
`git am --3way`; run the gate named in that part's `PATCH.md`. Parts 4–6 build the production app;
Part 7 runs the full `make test` suite. Part 3 is a preserved historical foundation and has the
narrower, documented `make test-packages` gate. See
[PATCH-SERIES.md](PATCH-SERIES.md).
