---
id: T6
title: "Add WorklogFormatter with the fixed Markdown grammar and escaping"
layer: "domain"
deps: ["T5"]
acs: ["AC-06", "AC-09", "AC-11", "AC-13", "AC-14"]
files_hint: ["App/FocusBar/Today/WorklogFormatter.swift", "App/FocusBarTests/WorklogFormatterTests.swift", "App/FocusBarTests/WorklogEscapingTests.swift"]
owner: "Andrii R"
estimate: "M"
status: "done"
---

# T6 — Add WorklogFormatter with the fixed Markdown grammar and escaping

## Why

[adr/0006](../adr/0006-fix-the-worklog-as-a-locale-independent-escaped-markdown-grammar.md); spec AC-09, AC-11.

## What

Date, time and duration strings shared by the view and the worklog; the whole document; the escaping function.

## Definition of Done

- [ ] Snapshot of the mixed-day fixture, plus one with the incomplete note line and one with the setting off
- [ ] 0 differing bytes across three locales and two runs
- [ ] One case per escaped character; line breaks and blank runs fold to one space; every session on exactly one line
- [ ] Inputs shaped like a heading, list item, table row, code fence or link come out literal
- [ ] Document ends with a single line feed
- [ ] `make vet && make test` green

## Notes

The snapshot lives in the test source, not in a resource file, so a grammar change is a visible diff.
