---
id: T8
title: "Publish storeRevision from the coordinator"
layer: "app"
deps: ["T7"]
acs: ["AC-04", "AC-08"]
files_hint: ["App/FocusBar/Session/SessionPersistenceCoordinator.swift", "App/FocusBarTests/SessionPersistenceStoreRevisionTests.swift"]
owner: "Andrii R"
estimate: "S"
status: "todo"
---

# T8 — Publish storeRevision from the coordinator

## Why

[adr/0003](../adr/0003-publish-a-store-revision-counter-for-live-refresh.md); sad §11 risk on a missed increment site.

## What

An observable counter incremented at the five sites ADR-0003 names.

## Definition of Done

- [ ] Five increment-site tests
- [ ] A snapshot-only transition write and a failed note save do not advance it
- [ ] `make vet && make test` green

## Notes

Same file as T7.
