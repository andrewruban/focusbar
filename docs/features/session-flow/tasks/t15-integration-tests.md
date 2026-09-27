---
id: T15
title: "App-bundle integration tests: live vs reconciled, staleness, degraded permission, shared container"
layer: "tests"
deps: ["T14"]
acs: ["AC-06", "AC-07", "AC-07b", "AC-08", "AC-09", "AC-10", "AC-11"]
files_hint: ["App/FocusBarTests/"]
owner: "Andrii R"
estimate: "L"
status: "todo"
---

# T15 — App-bundle integration tests: live vs reconciled, staleness, degraded permission, shared container

## Why

Derives from [spec §10 QG-1](../sad.md) and the full AC-06→AC-11 cluster — the end-to-end proof
that the pieces built in T1–T14 actually cohere against the real composition root, mirroring
`CompositionSettingsWiringTests`'s precedent for AC-12 in `settings-presets`.

## What

A behavioral test proving `SessionEnrichmentStore` shares the **one** physical container with
`SessionStore`/`SettingsStore` (AC-06) by writing through both and reopening the same URL from
independent instances. Host-loop tests with an injected `Clock` proving: a live completion notifies
+ sounds within the ≤1s cadence (AC-07); an already-auto-chained completion's notification carries
no actions (AC-07b); a `reconcile()`-materialized completion fires neither (AC-08); a stale
notification tap is a no-op (AC-09); a declined-then-later-granted permission cycle resumes
notifying with no reset (AC-10); sound plays regardless of permission state (AC-11).

## Definition of Done

- [ ] All six behavioral proofs above pass against the real `AppComposition` wiring, not a hand-built
      double
- [ ] `make test` (packages + app bundle) is green
- [ ] lint + vet clean

## Notes

This is the feature's closing gate — the same one CLAUDE.md names as non-negotiable before shipping.
