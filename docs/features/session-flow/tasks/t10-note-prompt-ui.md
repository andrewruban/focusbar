---
id: T10
title: "Post-session note prompt (passive, single-slot queue)"
layer: "ui"
deps: ["T2"]
acs: ["AC-12", "AC-13"]
files_hint: ["App/FocusBar/Popover/"]
owner: "Andrii R"
estimate: "M"
status: "todo"
---

# T10 — Post-session note prompt (passive, single-slot queue)

## Why

Derives from [spec AC-12/AC-13](../spec.md) and [sad §6 Flow G](../sad.md) — strictly passive,
never steals window focus (spec §1 committed approach, sad QG-3).

## What

A new note-prompt view shown inside the popover when it opens and ≥1 live focus is unresolved:
finds the oldest unresolved focus via `SessionEnrichmentStoring`, offers a ≤200-char field + a skip
action. Submitting or skipping calls `attachNote` (skip = `nil` text) — permanent, never re-asked.
Never calls `NSApp.activate` or any focus-stealing API.

## Definition of Done

- [ ] A test proves only the oldest unresolved focus is offered when several are pending
- [ ] A test proves skip is permanent (the same session never re-prompts)
- [ ] A behavioral check confirms no activation-policy call fires when the prompt becomes eligible
- [ ] lint + vet clean
