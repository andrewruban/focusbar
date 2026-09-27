---
id: T6
title: "SoundPlayer: app-played completion sound + mute"
layer: "infra"
deps: ["T2"]
acs: ["AC-11"]
files_hint: ["App/FocusBar/Sound/SoundPlayer.swift"]
owner: "Andrii R"
estimate: "S"
status: "todo"
---

# T6 — SoundPlayer: app-played completion sound + mute

## Why

Derives from [spec AC-11](../spec.md) and [sad §4 ADR-0003](../sad.md) — the sound is app-played,
never attached to the notification's own payload, so it works independently of notification
permission.

## What

`App/FocusBar/Sound/SoundPlayer.swift`: protocol + an `NSSound`-backed adapter. Plays `Glass` on a
live focus completion, `Pop` on a live break completion (spec §8 default). Reads the mute flag via
`SessionEnrichmentStoring.loadSoundMuted()` before every play.

## Definition of Done

- [ ] A test proves the sound plays with permission absent/declined (no dependency on
      `NotificationManager`'s state at all)
- [ ] A test proves muting silences every subsequent completion until unmuted
- [ ] lint + vet clean
