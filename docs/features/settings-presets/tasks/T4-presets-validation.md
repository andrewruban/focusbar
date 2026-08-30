---
id: T4
title: "Rhythm presets + floor-only validation + Custom derivation"
layer: "domain"
deps: []
acs: ["AC-01", "AC-03", "AC-04", "AC-05"]
files_hint: ["App/FocusBar/Settings/Presets.swift", "App/FocusBar/Settings/RhythmValidation.swift", "App/FocusBarTests/PresetsTests.swift", "App/FocusBarTests/RhythmValidationTests.swift"]
owner: "Tech Lead"
estimate: "M"
status: "todo"
---

# T4 — Rhythm presets + floor-only validation + Custom derivation

## Why

Derives from [spec §1](../spec.md) (three named presets, Deep Work default), AC-03/AC-04 (floor-only
validation), and AC-05/§8 OQ-3 (Custom is purely derived, nothing stored — resolved by
[ADR-0003](../adr/0003-typed-columns-for-stored-settings.md)). Lives in the App target, not
`FocusCore`: editing/validating/persisting `AppSettings` is explicitly out of the frozen engine's
scope (`public-api.md` §1.7).

## What

- `App/FocusBar/Settings/Presets.swift` — the three immutable presets (Deep Work, Classic, Sprint) as
  compile-time constants, each carrying the four rhythm numbers only (no toggles — those are
  independent of any preset).
- `App/FocusBar/Settings/RhythmValidation.swift` — pure functions: a duration is valid iff `> 0` and
  finite (rejects empty/zero/negative/non-numeric/non-finite, accepts fractional minutes); the
  long-break threshold is valid iff `>= 1`, no upper bound. Each failure carries a plain-language
  message naming the rule.
- A comparator: given the four current numbers, return the matching preset or `.custom` — pure
  equality against the three constants, nothing stored.

## Definition of Done

- [ ] Unit test: Deep Work's four numbers match the spec's stated default.
- [ ] Unit test: each of empty/zero/negative/non-numeric/non-finite is rejected with the "positive
      length required" message (AC-03); a duration with no upper bound is never rejected for being
      large.
- [ ] Unit test: a threshold of 0 is rejected naming "at least one focus must precede a long break"
      (AC-04); a very large threshold is accepted.
- [ ] Unit test: four numbers matching a preset exactly resolve to that preset; any other four
      numbers resolve to `.custom` (AC-01/AC-05).
- [ ] lint + vet clean.

## Notes

No `FocusCore` change — this is app-layer domain logic sitting in front of `AppSettings`, not a
change to the frozen contract. T5 (`SettingsController`) is the only consumer.
