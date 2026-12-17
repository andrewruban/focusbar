---
id: T15
title: "Update the README and roadmap for the Today view and worklog"
layer: "docs"
deps: ["T14"]
acs: []
files_hint: ["README.md", "docs/roadmap.md", "docs/features/today-worklog/tasks/tracker.md"]
owner: "Andrii R"
estimate: "S"
status: "todo"
---

# T15 — Update the README and roadmap for the Today view and worklog

## Why

CLAUDE.md writing rules.

## What

User-facing description and the roadmap status. The changelog and the part report are written by `ship`.

## Definition of Done

- [ ] README matches the shipped behaviour and names the known inaccuracies (sleep-inflated overtime, unsaved completion after relaunch)
- [ ] Artifact sweep run after the last code change
- [ ] `make vet && make test` green

## Notes

No part report here.
