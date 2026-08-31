# Reports index — send status

Tracks whether each part's report has been sent (to whoever the reports go to) — kept as **one
table here**, not in folder names, so marking a part sent never touches a path any other file
links to. Update this file when you send a part; nothing else needs to change.

The **Content** column below is the short version; each part also has its own `SUMMARY.txt` (1–3
plain-text sentences) for a scan without opening the full report.

| Part | Feature | Version | Content | Status | Sent |
|---|---|---|---|---|---|
| [part1](part1/) | Menu-bar MVP | `v0.1.0` | Full report | ✅ Sent | — |
| [part2](part2/) | Session persistence | `v0.2.0` | Full report | ✅ Sent | — |
| [part3](part3/) | Settings presets | `v0.3.0` | Full report (narrative) + code chunk 1/5 | ✅ Sent | 2026-08-31 |
| [part4](part4/) | Settings presets | `v0.3.0` | Code chunk 2/5 (no separate narrative — see part3) | ⬜ Not sent | — |
| [part5](part5/) | Settings presets | `v0.3.0` | Code chunk 3/5 (no separate narrative — see part3) | ⬜ Not sent | — |
| [part6](part6/) | Settings presets | `v0.3.0` | Code chunk 4/5 (no separate narrative — see part3) | ⬜ Not sent | — |
| [part7](part7/) | Settings presets | `v0.3.0` | Code chunk 5/5 (no separate narrative — see part3) | ⬜ Not sent | — |

**Sent** column: fill in the date you actually sent it (`2026-08-31`, etc.) when you flip a row to
✅. Left blank above for part1/part2 since the exact date isn't tracked yet — fill in if it matters.

Parts 3–7 are one feature (`settings-presets`) split across five parts because its diff was too
large for one — see `part3/exports/full-report.md`'s header for why, and
`docs/conventions/part-reports.md`'s "When one feature's diff is too large for one part" for the
convention. Sending "part3" only sends the narrative and its first code chunk; if whoever you're
sending this to needs the full code, all five need to go.
