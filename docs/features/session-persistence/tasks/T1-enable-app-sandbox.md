---
id: T1
title: "Enable App Sandbox entitlement"
layer: "wiring"
deps: []
acs: ["AC-08"]
files_hint: ["App/FocusBar/FocusBar.entitlements", "project.yml"]
owner: "Tech Lead"
estimate: "S"
status: "todo"
---

# T1 — Enable App Sandbox entitlement

## Why

Derives from [ADR-0001](../adr/0001-enable-app-sandbox-before-the-first-persisted-write.md): the
sandbox must exist before the first byte is persisted, not retrofitted later when a real store
already has history in it. [spec AC-08](../spec.md) requires container confinement as the access
boundary.

## What

Add `App/FocusBar/FocusBar.entitlements` with `com.apple.security.app-sandbox` set, and wire it into
`project.yml` (`CODE_SIGN_ENTITLEMENTS` on the `FocusBar` target). No other target changes — this task
adds zero persistence code, only the sandbox boundary.

## Definition of Done

- [ ] `xcodegen generate` picks up the entitlements file with no errors.
- [ ] CI (`xcodebuild test`, `CODE_SIGNING_ALLOWED: NO`) still builds and tests green.
- [ ] A **locally signed** build (not CI — see the epic's Hard Rules) launches, and its data directory
      resolves inside `~/Library/Containers/com.focusbar.app/Data/…`.
- [ ] lint + vet clean.

## Notes

CI cannot verify real sandbox confinement (`CODE_SIGNING_ALLOWED: NO` means entitlements never
activate there — sad.md §10's verification note). The local-signed-build check above is the only real
proof; capture its output for the monthly report evidence.
