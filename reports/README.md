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

**Sent** column: fill in the date you actually sent it (`2026-08-31`, etc.) when you flip a row to
✅. Left blank above for part1/part2 since the exact date isn't tracked yet — fill in if it matters.

Parts 8–11 continue the sequence, one commit each on a `report/…` branch: part 8 applies after
part 7, part 9 after part 8, part 10 after part 9, part 11 after part 10. Each gate is `make test`.

**Not in any part yet:** the fixes from the owner's runs of the real app on 2026-12-18 — the
Today side's session list drawn at zero height in the popover, the missing quit control and ⌘Q
item, the menu on the menu-bar item, the settings window opening as a narrow strip, the popover
opening well below the menu bar, and the popover staying open after a click outside it. They are
part of `v0.5.0`. They landed on `sdd/today-worklog` after part 11 was generated; parts are immutable, so they
are in none. Whether they become a part, and which number, is the owner's decision.

Parts 3–7 are an ordered patch sequence for `settings-presets`. Part 3 has already been sent;
send **Part 4 next**, then Parts 5, 6, and 7 in that order. Each folder has a canonical
`patches/partN.patch`, its own [`PATCH.md`](part4/PATCH.md), and a standalone report. Apply with
`git am --3way`; run the gate named in that part's `PATCH.md`. Parts 4–6 build the production app;
Part 7 runs the full `make test` suite. Part 3 is a preserved historical foundation and has the
narrower, documented `make test-packages` gate. See
[PATCH-SERIES.md](PATCH-SERIES.md).
