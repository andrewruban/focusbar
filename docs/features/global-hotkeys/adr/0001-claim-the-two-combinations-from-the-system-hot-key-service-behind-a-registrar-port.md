---
status: Accepted
owner: "Andrii R"
reviewers: []
updated_at: "2026-12-20"
feature_size: "M"
ticket: "global-hotkeys"
---

# 0001 — Claim the two combinations from the system hot-key service behind a registrar port

- **Status:** Accepted
- **Date:** 2026-12-20
- **Deciders:** the SAD's author, under the owner's standing instruction of 2026-12-17 to take the
  recommended option. Not individually reviewed by the owner (Andrii R).

## Context

FocusBar must act on two key combinations while another app is active (spec AC-01, AC-02) and must
never receive any other key press or ask for a permission (AC-08). macOS offers one facility that
delivers chosen combinations to an app without seeing the rest of the keyboard: the hot-key
registration of the Carbon event manager (`RegisterEventHotKey` with an application event handler),
which sandboxed App Store apps use today. The facilities that watch the keyboard instead — a global
key-event monitor, an event tap — need an Accessibility or Input Monitoring grant and see every key,
so AC-08 already excludes them; they are not options below. What remains open is how FocusBar talks
to that service: the press path, availability (AC-07), release on off and at quit (AC-06, AC-09) and
key labels (AC-15) must all be testable in a host that cannot deliver a real press.

## Decision drivers

- Spec AC-08 and §6 "Key presses observed": 0 other key presses, 0 permission prompts.
- Spec §6 "Status honesty": 0 cases of a shortcut shown available while not held, over every outcome
  the service can report — needs a substitute that can refuse.
- Spec §6 "Switch applied" / "Released at quit": counted held combinations — needs a substitute that
  counts.
- SAD §2 convention: system services sit behind an app-layer protocol with a production adapter and
  a test double (`LoginItemControlling` / `FakeLoginItem`).

## Considered options

1. **A `GlobalShortcutRegistering` port with a system adapter** (`SystemHotKeyRegistrar`): claim and
   release a `GlobalShortcut`, report the outcome (granted, refused by the service, clashing with an
   enabled macOS system shortcut), deliver key-down / key-up with a time. A recording double in the
   test target grants or refuses per shortcut and emits presses.
2. **Call the hot-key service directly from the shortcut controller**, with no protocol; test the
   press handling by calling the controller's handler, and leave registration to manual checks.

## Decision outcome

**Chosen:** Option 1. Availability, release and status honesty are where AC-07, AC-06 and AC-09
can fail silently; option 2 leaves exactly those to manual checks and makes the "0 held after quit"
and "0 shown available while not held" rows unmeasurable in the suite. The adapter also owns the two
service-specific facts the rest of the app must not know: a press is a key-down after a key-up (SAD
§8), and an enabled system shortcut on the same combination counts as unavailable.

## Consequences

**Positive**
- AC-08 is a property of the mechanism: nothing in FocusBar is on the path of other key presses.
- Every outcome the service can report is driven in the suite through the double.
- A future replacement of the C-era service (SAD §11) is one adapter.

**Negative**
- The adapter itself — the C callback, the event handler, the system-shortcut lookup — is
  exercised only in the running app; the suite tests everything around it.
- Other apps' non-exclusive registrations of the same combination stay invisible (SAD §8, §11).

**Neutral**
- The Carbon framework becomes a dependency of the app target; it is a system framework, not a
  third-party one.

## Links

- Spec: [[../spec.md]] AC-06, AC-07, AC-08, AC-09
- SAD: [[../sad.md]] §4, §8
- Related ADR: [[0004-queue-presses-behind-the-launch-restore-and-the-wake-realignment]]
