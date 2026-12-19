---
id: T14
title: "Write the app-settings user guide and update the README and roadmap"
layer: "docs"
deps: ["T13"]
acs: ["AC-02", "AC-09", "AC-17"]
files_hint: ["docs/user-guide/app-settings.md", "README.md", "ROADMAP.md"]
owner: "Andrii R"
estimate: "S"
status: "done"
---

# T14 — Write the app-settings user guide and update the README and roadmap

## Why

SAD §11 names three facts only a guide can carry.

## What

`docs/user-guide/app-settings.md`; README feature list; ROADMAP Month 6 status.

## Definition of Done

- [x] Every §11 row that names the user guide is covered
- [x] No claim of a manual check that was not run

## Outcome

- `docs/user-guide/app-settings.md`: open at login (the three states, macOS's report on every
  showing, the refusal line), the Dock icon and what clicks do with it shown, the three formats and
  what each hides, reaching FocusBar when its item is hidden, and the reset (what it removes and
  does not, the confirmation, each refusal, the concurrent-session rule, afterwards, failure, open at
  login still on).
- SAD §11 rows naming the user guide: the reopen ignored in the first instants of a launch ("When
  you cannot see the menu-bar item") and running from Applications for the login item ("Open at
  login") — both covered.
- No manual check is claimed: the guide describes behaviour, and every behaviour only a real run can
  show (the Dock icon appearing, a real login, approval, VoiceOver, a notification click with the Dock
  icon shown) is listed as not run in the T13 outcome. Escape on the confirmation is not described —
  it is handled since review 2026-12-19 but unverified on the real app (T12 outcome).
- README: an "App settings" section beside "Today and the worklog". ROADMAP: Month 6 status — the
  four slices and where each stands.
