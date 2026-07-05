# ADR 0004 — Project generation: XcodeGen (text project.yml)

- **Status:** Accepted
- **Date:** 2026-07-03
- **Deciders:** FocusBar author (via `survey`)

## Context

The skeleton (and much later work) will be materialized by an agent (`implement`) editing text files. A
hand-checked-in `.xcodeproj` is a binary-ish pbxproj blob: agent edits to it are fragile and it is
notoriously merge-hostile. The app still needs a real Xcode app target (App Sandbox, entitlements,
`Info.plist` with `LSUIElement`, Mac App Store submission) — a pure SPM executable can't express those.

## Decision

Define the Xcode project in a **text `project.yml` consumed by XcodeGen**; generate the `.xcodeproj`
locally with `xcodegen generate`. The `.xcodeproj` is **git-ignored**; `project.yml`, the SPM package
manifests, entitlements, and `Info.plist` are the source of truth in version control.

The app target links the local `FocusCore` / `FocusData` packages; `project.yml` declares the sandbox
entitlement, `LSUIElement`, the login-item helper config, and the test targets.

## Consequences

- (+) Agent- and diff-friendly project definition; reproducible generation; no merge conflicts on pbxproj.
- (+) Keeps the App Store-capable app target the spec (§9) requires.
- (−) Contributors must run `xcodegen generate` after pulling structural changes (documented in
  `CLAUDE.md`). A `Makefile`/bootstrap script hides this.
- Reversible (switch to Tuist or a committed project later) but foundational to how the repo is laid out.
