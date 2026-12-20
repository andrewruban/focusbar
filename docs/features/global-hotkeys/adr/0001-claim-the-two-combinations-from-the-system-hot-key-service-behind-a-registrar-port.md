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

Both options put the service behind a protocol, as the SAD §2 convention requires; they differ in
what the protocol speaks.

1. **A port in the feature's own terms** (`GlobalShortcutRegistering`, adapter
   `SystemHotKeyRegistrar`): claim and release a `GlobalShortcut`; the outcome is an availability
   value (granted, refused by the service, clashing with an enabled macOS system shortcut); raw
   key-down / key-up events arrive with a time. The adapter does the service-specific work —
   translating status codes, looking up system shortcuts — and nothing else. A recording double
   grants or refuses per shortcut and emits events.
2. **A thin port in the service's terms** — key code, modifier mask, the service's status code and
   hot-key identifier — with the meaning of each status and the system-shortcut lookup decided in
   the shortcut controller.

## Decision outcome

**Chosen:** Option 1. With option 2 the meaning of the service's status codes — exactly where AC-07
can fail silently — lives in the controller and is tested only through codes the test invents;
with option 1 the suite drives every availability the feature can show, and the "0 held after quit"
and "0 shown available while not held" rows are measured against the double. The adapter forwards
raw events only: what counts as a press (a key-down after a key-up) is decided by the pure
`ShortcutPressFilter`, so that rule is tested in the suite too (SAD §8).

## Consequences

**Positive**
- AC-08 is a property of the mechanism: nothing in FocusBar is on the path of other key presses.
- Every outcome the service can report is driven in the suite through the double.
- A future replacement of the C-era service (SAD §11) is one adapter.

**Negative**
- The adapter itself — the C callback, the event handler, the status translation, the
  system-shortcut lookup — is exercised only in the running app; the suite tests everything around
  it.
- Other apps' non-exclusive registrations of the same combination stay invisible (SAD §8, §11).

**Neutral**
- The Carbon framework becomes a dependency of the app target; it is a system framework, not a
  third-party one.

## Links

- Spec: [[../spec.md]] AC-06, AC-07, AC-08, AC-09
- SAD: [[../sad.md]] §4, §8
- Related ADR: [[0004-queue-presses-behind-the-launch-restore-and-the-wake-realignment]]
